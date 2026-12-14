//
//  fishhook.c
//

#include "fishhook.h"

#include <dlfcn.h>
#include <mach/mach.h>
#include <mach/mach_host.h>
#include <mach/vm_prot.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach/vm_map.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/types.h>

#ifndef INDIRECT_SYMBOL_LOCAL
#define INDIRECT_SYMBOL_LOCAL 0x80000000
#endif
#ifndef INDIRECT_SYMBOL_ABS
#define INDIRECT_SYMBOL_ABS 0x40000000
#endif

struct rebindings_entry {
    struct rebinding *rebindings;
    size_t n;
    struct rebindings_entry *next;
};

static struct rebindings_entry *g_head = NULL;

static int prepend_rebindings(struct rebindings_entry **head,
                              struct rebinding rebindings[], size_t n) {
    struct rebindings_entry *e = (struct rebindings_entry *)calloc(1, sizeof(*e));
    if (e == NULL) return -1;
    e->rebindings = (struct rebinding *)calloc(n, sizeof(struct rebinding));
    if (e->rebindings == NULL) { free(e); return -1; }
    memcpy(e->rebindings, rebindings, n * sizeof(struct rebinding));
    e->n = n;
    e->next = *head;
    *head = e;
    return 0;
}

static void zk_page_writable(void *addr, size_t size) {
    if (addr == NULL || size == 0) return;
    vm_size_t pageSize = 0;
    if (host_page_size(mach_host_self(), &pageSize) != KERN_SUCCESS || pageSize == 0) {
        pageSize = 4096;
    }
    vm_address_t start = (vm_address_t)addr & ~(vm_address_t)(pageSize - 1);
    vm_address_t end = (vm_address_t)addr + (vm_address_t)size;
    vm_protect(mach_task_self(), start, (vm_size_t)(end - start), false,
               VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
}

static void rebind_section(struct rebindings_entry *head, struct section_64 *section,
                           intptr_t slide, struct nlist_64 *symtab, char *strtab,
                           uint32_t *indirect_symtab) {
    if (section == NULL || indirect_symtab == NULL || symtab == NULL || strtab == NULL) return;
    // arm64e dùng con trỏ có chữ ký -> bỏ qua
    if (strcmp(section->sectname, "__auth_got") == 0 ||
        strcmp(section->sectname, "__auth_ptr") == 0) return;

    uint32_t *indices = indirect_symtab + section->reserved1;
    void **bindings = (void **)((uintptr_t)slide + (uintptr_t)section->addr);
    size_t count = (size_t)(section->size / sizeof(void *));
    if (count == 0) return;

    zk_page_writable(bindings, (size_t)section->size);

    for (size_t i = 0; i < count; i++) {
        uint32_t symidx = indices[i];
        if (symidx == INDIRECT_SYMBOL_ABS || symidx == INDIRECT_SYMBOL_LOCAL ||
            symidx == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) continue;

        uint32_t strx = symtab[symidx].n_un.n_strx;
        if (strx == 0) continue;
        char *name = strtab + strx;
        if (name[0] == '\0' || name[1] == '\0') continue;

        for (struct rebindings_entry *cur = head; cur != NULL; cur = cur->next) {
            for (size_t j = 0; j < cur->n; j++) {
                if (strcmp(&name[1], cur->rebindings[j].name) != 0) continue;
                if (cur->rebindings[j].replaced != NULL &&
                    bindings[i] != cur->rebindings[j].replacement) {
                    *(cur->rebindings[j].replaced) = bindings[i];
                }
                bindings[i] = cur->rebindings[j].replacement;
                goto next_symbol;
            }
        }
    next_symbol:;
    }
}

static void rebind_image(struct rebindings_entry *head, const struct mach_header *header,
                         intptr_t slide) {
    if (header == NULL) return;
    if (header->magic != MH_MAGIC_64) return;

    const struct mach_header_64 *mh = (const struct mach_header_64 *)header;
    const struct load_command *cmd = (const struct load_command *)(mh + 1);

    uint64_t linkedit_base = 0;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;
    const struct segment_command_64 *linkedit_seg = NULL;
    const struct segment_command_64 *data_seg = NULL;
    const struct segment_command_64 *data_const_seg = NULL;

    for (uint32_t i = 0; i < mh->ncmds; i++) {
        if (cmd->cmdsize < sizeof(struct load_command)) return;
        if (cmd->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)cmd;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) {
                linkedit_seg = seg;
                linkedit_base = (uint64_t)slide + seg->vmaddr - seg->fileoff;
            } else if (strcmp(seg->segname, "__DATA") == 0) {
                data_seg = seg;
            } else if (strcmp(seg->segname, "__DATA_CONST") == 0) {
                data_const_seg = seg;
            }
        } else if (cmd->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)cmd;
        } else if (cmd->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)cmd;
        }
        cmd = (const struct load_command *)((uintptr_t)cmd + cmd->cmdsize);
    }

    if (linkedit_seg == NULL || symtab_cmd == NULL || dysymtab_cmd == NULL) return;

    struct nlist_64 *symtab = (struct nlist_64 *)(linkedit_base + symtab_cmd->symoff);
    char *strtab = (char *)(linkedit_base + symtab_cmd->stroff);
    uint32_t *indirect_symtab = (uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    const struct segment_command_64 *segs[2];
    segs[0] = data_seg;
    segs[1] = data_const_seg;

    for (int s = 0; s < 2; s++) {
        const struct segment_command_64 *seg = segs[s];
        if (seg == NULL || seg->nsects == 0) continue;
        const struct section_64 *sect = (const struct section_64 *)((uintptr_t)seg +
                                                                    sizeof(struct segment_command_64));
        for (uint32_t i = 0; i < seg->nsects; i++) {
            if (strcmp(sect[i].sectname, "__la_symbol_ptr") == 0 ||
                strcmp(sect[i].sectname, "__nl_symbol_ptr") == 0 ||
                strcmp(sect[i].sectname, "__got") == 0) {
                rebind_section(head, (struct section_64 *)&sect[i], slide,
                               symtab, strtab, indirect_symtab);
            }
        }
    }
}

static void rebind_all_images(const struct mach_header *header, intptr_t slide) {
    if (g_head == NULL) return;
    rebind_image(g_head, header, slide);
}

int rebind_symbols_image(void *header, intptr_t slide,
                         struct rebinding rebindings[], size_t n) {
    if (prepend_rebindings(&g_head, rebindings, n) != 0) return -1;
    rebind_image(g_head, (const struct mach_header *)header, slide);
    return 0;
}

int rebind_symbols(struct rebinding rebindings[], size_t n) {
    if (prepend_rebindings(&g_head, rebindings, n) != 0) return -1;

    uint32_t total = _dyld_image_count();
    for (uint32_t i = 0; i < total; i++) {
        rebind_image(g_head, _dyld_get_image_header(i), _dyld_get_image_vmaddr_slide(i));
    }
    _dyld_register_func_for_add_image(rebind_all_images);
    return 0;
}

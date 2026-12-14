//
//  fishhook.h - hook hàm C trong app đã biên dịch (bản gọn, tự viết)
//
//  Quét __DATA / __DATA_CONST (__la_symbol_ptr, __nl_symbol_ptr, __got),
//  tìm tên symbol trong LC_SYMTAB / LC_DYSYMTAB rồi thay con trỏ.
//

#ifndef ZK_FISHHOOK_H
#define ZK_FISHHOOK_H

#include <stddef.h>
#include <stdint.h>

struct rebinding {
    const char *name;      // tên symbol, ví dụ "stat"
    void       *replacement;
    void      **replaced;  // nhận hàm gốc
};

int rebind_symbols(struct rebinding rebindings[], size_t rebindings_nel);
int rebind_symbols_image(void *header, intptr_t slide,
                         struct rebinding rebindings[], size_t rebindings_nel);

#endif

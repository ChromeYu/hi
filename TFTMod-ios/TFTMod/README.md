# TFT Mod iOS — bản mod menu client-side (Đấu Trường Chân Lý)

Project này tạo ra **TFTMod.dylib** — một tweak nhỏ chèn vào app TFT iOS, mở menu nổi trong game
để bật/tắt vài thứ ở phía máy (client). Không đụng gì tới dữ liệu trên server Riot.

---

## 1. Có gì trong menu

| Mục | Tác dụng | Mặc định |
|---|---|---|
| Mở khoá FPS (120Hz) | Ép `CADisplayLink` + `UIScreen.maximumFramesPerSecond` lên 120 | BẬT |
| Chặn Adjust | Chặn request tới adjust.com / adj.st | BẬT |
| Chặn Braze | Chặn braze.com / appboy | BẬT |
| Chặn Sentry | Chặn sentry.io | BẬT |
| Chặn Facebook SDK | Chặn facebook.com / fbcdn | BẬT |
| Chặn Firebase | Chặn firebase / googleapis / crashlytics | TẮT (dễ làm lỗi đăng nhập) |
| Bỏ kiểm tra jailbreak | Hook `access/stat/lstat/open/fopen/getenv/fork/system` + `NSFileManager` + `canOpenURL` | BẬT |
| Supersampling (thử nghiệm) | Nhân `drawableSize` của CAMetalLayer lên 1.3× | TẮT |

Nút **⚙️** nổi, kéo được, bấm để mở bảng. Trong bảng có nút **"Tắt tất cả (nếu game lỗi)"** —
nếu bật cái gì đó làm app văng, mở lại app rồi bấm nút này là về mặc định an toàn.

### KHÔNG làm được (đừng mất thời gian)
Đây là game PvP **server-authoritative**, Riot tính toàn bộ ở server:

- ❌ Vàng / máu / item / tướng / roll / sát thương — server trả kết quả, sửa client vô nghĩa
- ❌ Mở khoá skin, Little Legend, RP — nằm trong DB của Riot, không có trong client
- ❌ Unpack/repack asset `.ucas/.utoc` — bị mã hoá AES, không có key
- ❌ ESP / aim / auto-roll — Vanguard phát hiện, ban phần cứng

---

## 2. Cảnh báo thật lòng

- App có **Riot Vanguard (RGIVanguard)**. Nó có event `VanguardCheaterDetected` và `HardwareBanned`.
  Chèn dylib **có thể** bị coi là can thiệp client → rủi ro ban tài khoản/máy. Đây là rủi ro thật,
  không phải câu cho vui.
- Muốn an toàn nhất: chỉ bật **FPS + chặn telemetry + bỏ check jailbreak**, đừng bật supersampling,
  và nên thử trên tài khoản phụ trước.
- Bản mod này chỉ sửa những gì **hợp pháp về mặt kỹ thuật là client-side** (khung hình, quyền riêng tư,
  kiểm tra môi trường máy), không tạo lợi thế trong trận.

---

## 3. Build ra dylib

### Cách A — GitHub Actions (không cần Mac, khuyến nghị)

1. Tạo repo mới trên GitHub (private cũng được), đẩy toàn bộ thư mục này lên.
2. Vào tab **Actions** → chọn **build-tftmod** → **Run workflow**.
3. Khoảng 1–2 phút, tải **Artifacts → TFTMod-build** → bên trong có `TFTMod.dylib`.

Muốn Actions chèn dylib vào IPA luôn: khi bấm **Run workflow**, điền ô `ipa_url` bằng link tải
trực tiếp file IPA (link phải tải được bằng `curl`, ví dụ link Google Drive dạng direct, hoặc
upload lên file host). Kết quả artifact sẽ có `TFTMod-game-mod.ipa` — tải về ký là xong.

### Cách B — Máy Mac có Xcode

```bash
bash build.sh
# -> build/TFTMod.dylib
```

### Cách C — Nhờ người có Mac build hộ

Gửi nguyên thư mục này, bảo họ chạy `bash build.sh`.

---

## 4. Chèn dylib vào IPA (nếu bạn tự build dylib)

Chỉ cần Python 3, không cài thêm gì:

```bash
python3 tools/inject.py "game.ipa" "TFTMod.dylib" -o "game-mod.ipa"
```

Script sẽ:
1. Mở IPA, đọc `Info.plist` để biết binary chính
2. Thêm lệnh nạp `@executable_path/TFTMod.dylib` vào binary (arm64)
3. Chép `TFTMod.dylib` vào `.app`
4. Xoá `TFTModIOS.dylib` rác (bản IPA bạn đang có nhét file này nhưng binary **không hề nạp nó**)
5. Ghi `-ExecCmds="t.MaxFPS=120,r.MobileHDR=1"` vào `uecommandline.txt`
6. Xoá `_CodeSignature` cũ (để Esign ký lại)

Tuỳ chọn:

```bash
--no-cvars            # không ghi cvar vào uecommandline.txt
--cvars "a=1,b=2"     # đổi danh sách cvar
--keep-junk           # giữ TFTModIOS.dylib
--load-path ...       # đổi đường dẫn nạp (mặc định @executable_path/TFTMod.dylib)
```

---

## 5. Ký và cài

1. Mở **Esign** (轻松签) trên iPhone.
2. Import `game-mod.ipa` vừa tạo.
3. Ký bằng chứng chỉ của bạn (Esign → Sign → chọn cert).
4. Cài, mở app. Sau khoảng 2–4 giây sẽ thấy nút **⚙️** bên phải màn hình.

> Nếu cài xong mở app trắng xoá/văng ngay: khả năng cao do bản IPA gốc chưa decrypt đúng
> hoặc cert ký không khớp — thử ký lại bằng Esign với cert khác.

---

## 6. Cấu trúc project

```
TFTMod/
├── src/
│   ├── TFTMod.m        # toàn bộ hook (FPS, telemetry, jailbreak bypass, supersampling)
│   ├── Menu.m/.h       # nút nổi + bảng bật/tắt
│   ├── Prefs.m/.h      # lưu cài đặt (NSUserDefaults)
│   └── fishhook.c/.h   # hook hàm C trong binary đã build (tự viết, không cần substrate)
├── tools/
│   └── inject.py       # chèn dylib vào IPA + sửa mach-o load commands
├── build.sh            # build dylib bằng clang trong Xcode
├── .github/workflows/
│   └── build.yml       # build tự động trên macOS runner
└── README.md
```

Không cần jailbreak, không cần Theos, không cần substrate — hook ObjC bằng runtime,
hook hàm C bằng fishhook tự viết (quét `__la_symbol_ptr`, `__nl_symbol_ptr`, `__got`).

---

## 7. Cvar UE (tuỳ chọn)

`uecommandline.txt` là chỗ UE đọc thêm tham số khởi động. Mặc định script ghi:

```
-ExecCmds="t.MaxFPS=120,r.MobileHDR=1"
```

Vài cvar khác có thể thử (Riot có thể khoá, cái nào không ăn thì thôi):

| Cvar | Ý nghĩa |
|---|---|
| `t.MaxFPS=120` | trần khung hình |
| `r.MobileHDR=1` | bật HDR mobile |
| `r.ScreenPercentage=100` | tỉ lệ render |
| `r.ViewDistanceScale=1.5` | tầm nhìn xa hơn |
| `r.MobileContentScaleFactor=2` | độ phân giải render (nặng máy, cân nhắc) |

Đổi thì sửa trong `tools/inject.py` (`DEFAULT_CVARS`) hoặc truyền `--cvars "..."`.

---

## 8. Lỗi thường gặp

| Hiện tượng | Cách xử lý |
|---|---|
| Không thấy nút ⚙️ | Chờ thêm 5–10s ở màn hình chính; hoặc app chưa nạp dylib → kiểm tra lại `inject.py` in ra `verify OK` |
| Bật cái gì là văng | Mở lại app, bấm ⚙️ → "Tắt tất cả" |
| FPS không lên 120 | Máy không phải ProMotion (chỉ 60Hz), hoặc engine tự set lại FPS mỗi frame |
| Đăng nhập Riot lỗi | Tắt "Chặn Firebase" trong menu |
| Vào trận giật hơn | Tắt "Supersampling" |

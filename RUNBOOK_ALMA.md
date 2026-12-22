# Hướng dẫn dùng máy ảo Alma (cho người dùng tool EDA)

Cập nhật: 2026-12-14. Ghi chú quản trị (squashfs, fstab, dọn ổ) nằm ở `NOTE_ALMA.md`. Nhật ký Cerebrus nằm ở `NHATKY.md`.

## 1. Máy này là gì

| Mục | Giá trị |
|---|---|
| Loại | WSL2 trên Windows 11, distro tên `Alma` |
| Hệ điều hành | AlmaLinux 8.10, có systemd |
| User mặc định | `EDA`, home `/home/EDA` (`~`). Muốn dùng sudo thì hỏi admin lấy mật khẩu |
| Hostname | `<license_server>` |
| Tài nguyên | 12 CPU, khoảng 9G RAM, ổ `/` 1007G (còn trống khoảng 690G) |
| File ổ ảo | `E:\WSL\Alma\ext4.vhdx` |
| Tool EDA | `/opt/eda/{cadence,Synopsys,mentor,Ansys}` |
| PDK | `~/PDK`, `/opt/eda/PDK` |
| GUI | WSLg, `DISPLAY=:0` có sẵn. Gõ lệnh GUI là cửa sổ hiện trên Windows |

## 2. Bật, tắt, vào máy

Gõ trong PowerShell hoặc Windows Terminal:

| Việc | Lệnh |
|---|---|
| Vào máy | `wsl -d Alma` (vào thẳng user `EDA`, tự nạp `~/.bashrc`) |
| Chạy một lệnh từ Windows | `wsl -d Alma -- bash -ic "innovus -version"` (bắt buộc có `-i`, xem mục 3). Dòng `alias vcs=...` in ra đầu tiên là bình thường |
| Tắt riêng Alma | `wsl --terminate Alma` |
| Tắt toàn bộ WSL | `wsl --shutdown` |
| Xem trạng thái | `wsl -l -v` |
| Mở VS Code tại thư mục hiện tại | `code .` (gõ trong Alma) |

Lúc khởi động, máy tự chạy `/usr/local/sbin/fix_eda_mac.sh` để gán MAC cố định cho `eth0`. License phụ thuộc vào MAC này, nên đừng sửa script đó và đừng đổi cấu hình mạng.

## 3. Ba quy tắc bắt buộc

**Quy tắc 1: shell phải nạp `~/.bashrc`.**
Mọi PATH, biến môi trường và alias của tool đều nằm trong `~/.bashrc`. Shell mở bằng `wsl -d Alma` thì đã nạp sẵn. Các trường hợp sau thì **không** nạp, và tool sẽ báo `command not found` hoặc lỗi license:

- `wsl -d Alma -- bash -c "..."` (thiếu `-i`)
- script chạy bằng `bash script.sh`, cron, hoặc job do tool khác gọi

Cách sửa: thêm dòng sau vào đầu script.

```bash
PS1=x; source ~/.bashrc >/dev/null 2>&1
```

**Quy tắc 2: chạy `_syn_env` trước khi dùng tool Synopsys.**
Sau khi nạp `~/.bashrc`, biến license Synopsys vẫn trỏ tới server cũ. Hàm `_syn_env` chuyển nó sang server nội bộ. Một số lệnh (`dc_shell`, `pt_shell`, `icc2_shell`, `fc_shell`, `tmax`, ...) đã được alias để tự gọi `_syn_env`. Riêng `vcs`, `spyglass`, `rtl_shell`, `urg` và lệnh chạy trong script thì không, nên cứ gõ `_syn_env` một lần ngay sau khi mở shell.

**Quy tắc 3: chạy batch thì thêm `</dev/null`.**
Khi lỗi, nhiều tool mở prompt tương tác và đọc mất phần còn lại của script, ví dụ `icc2_shell`. Nên chạy như sau:

```bash
dc_shell -f run.tcl </dev/null | tee run.log
```

## 4. License: cái nào phải bật tay

| Hãng | Cần bật server? | Lệnh |
|---|---|---|
| Cadence | Không. Dùng file license, có sẵn trong `~/.bashrc` | |
| Calibre (Mentor/Siemens) | Không. Dùng file license | |
| Synopsys | **Có**, sau mỗi lần khởi động WSL | `syn_start` để bật, `syn_stat` để xem, `syn_stop` để tắt. Log ở `~/scl.log` |
| Ansys (RedHawk-SC) | **Có**, khi cần dùng | `ansys_start` để bật, `ansys_stat` để xem, `ansys_stop` để tắt. Log ở `~/ansys_logs/ansyslmd.log` |

Tool Synopsys báo lỗi license (`SEC-xx`) thì làm lần lượt:

1. Chạy `_syn_env`.
2. Chạy `syn_stat`. Không thấy dòng `Users of` nào thì chạy `syn_start`, đợi khoảng 10 giây, rồi chạy lại tool.
3. Lỗi kiểu `SX-3711` (license đang bị giữ tạm) thì đợi một lát rồi chạy lại.

**Không sửa** file license, biến `*_LICENSE_FILE`, hay các dòng license trong `~/.bashrc`.

## 5. Bảng tool và lệnh chạy

Tất cả lệnh dưới đây chạy được ngay trong shell đã nạp `~/.bashrc`.

### Cadence

| Tool | Phiên bản | Lệnh | Ghi chú |
|---|---|---|---|
| Innovus | 25.1 (mặc định) | `innovus` | |
| Innovus | 23.1 | `innovus23` hoặc `INNOVUS_VER=23 innovus` | |
| Genus | 23.1 | `genus` | iSpatial tự gọi Innovus 23.1. Genus 23 chỉ chạy được với Innovus 23–24 |
| Tempus / Voltus | 23.1 (SSV231) | `tempus`, `voltus` | |
| Conformal LEC | 23.2 | `lec` | |
| Xcelium | 23.09 | `xrun` | |
| Virtuoso | IC 23.1 (mặc định) | `virtuoso &` | |
| Virtuoso | IC 6.1.8 | `/opt/eda/cadence/IC618/tools.lnx86/dfII/bin/virtuoso &` | |
| Spectre | 24.1 | `spectre` | |
| Quantus | 23.1 | `quantus`, `qrc` | Wrapper trong `~/bin` đã tự đặt `OA_UNSUPPORTED_PLAT` |
| Modus | 20.1 | `modus` | Wrapper tự dựng môi trường. Không cần source `modus_env.sh` |
| PVS | 25.1 | `pvs`, `pvsgui` | Che lệnh `pvs` của LVM. `sudo pvs` vẫn là LVM |
| Joules | 23.1 | `joules`, `joules_studio` | |
| Cerebrus | 26.2 | `cerebrus` | Mặc định gọi Genus 23 + Innovus 23. Đặt `INNOVUS_VER=25` nếu flow cần Innovus 25 |
| Verisium Debug | 23.09 | `$VERISIUM_HOME/bin/indago` | Chưa có trong PATH |

### Synopsys (nhớ `_syn_env` và `syn_start`)

| Tool | Phiên bản | Lệnh |
|---|---|---|
| Design Compiler | V-2023.12-SP3 | `dc_shell`, `design_vision` |
| PrimeTime / PrimePower | W-2024.09 | `pt_shell`, `pwr_shell` |
| IC Compiler II | V-2023.12 | `icc2_shell` |
| Fusion Compiler | X-2025.06 | `fc_shell` |
| VCS | V-2023.12-SP2 | `vcs` (alias đã kèm `-full64`) |
| URG (coverage VCS) | V-2023.12-SP2 | `urg` (wrapper `~/bin/urg` sửa lỗi SEGV do sqlite) |
| Verdi | V-2023.12-SP2 | `verdi` |
| Formality | V-2023.12-SP3 | `fm_shell` |
| Library Compiler | V-2023.12-SP3 | `lc_shell` |
| TestMAX ATPG / DFT | V-2023.12-SP5 | `tmax`, `dft_shell` |
| StarRC | X-2025.06-SP1 | `StarXtract` |
| IC Validator | V-2023.12-SP5 | `icv`, `icv_vue` |
| SpyGlass | V-2023.12-SP1 | `$SPYGLASS_HOME/bin/sg_shell` (chưa có trong PATH) |
| RTL Architect | V-2023.12 | `$RTLA_HOME/bin/rtl_shell` (chưa có trong PATH) |
| DSO.ai | V-2023.12 | `dso_shell` |

### Hãng khác

| Tool | Phiên bản | Lệnh | Ghi chú |
|---|---|---|---|
| Calibre | 2025.1 | `calibre`, `calibredrv` (DESIGNrev, xem GDS) | |
| RedHawk-SC (Ansys) | 2022R1.2 | `redhawk_sc` | Chạy `ansys_start` trước |
| RISC-V GCC | 10.2.0 | `/opt/eda/riscv/xpack-riscv-none-embed-gcc-10.2.0-1.2/bin/riscv-none-embed-gcc` | Chưa có trong PATH |

## 6. PDK

| PDK | Đường dẫn | Ghi chú |
|---|---|---|
| SAED32 (Synopsys) | `~/PDK/SAED32_EDK`, NDM ở `~/PDK/ndm/saed32_rvt.ndm` | Đã dùng để test flow DC/ICC2/FC/PT/StarRC/TestMAX |
| GPDK45 (Cadence) | `~/PDK/GPDK45` | |
| FreePDK45 ADK | `~/PDK/freepdk-45nm-adk` | Có lib, LEF, GDS, rule Calibre |
| OpenRAM | `~/PDK/OpenRAM` | venv ở `~/PDK/openram-venv` |
| TSMC 65 GP | `/opt/eda/PDK/CRN65GPNEW` | |
| TSMC 28 | `~/PDK/TSMC28` | **Đang được chuẩn bị. Không đọc, ghi hay xóa** |

## 7. Chỗ làm việc và chỗ không được ghi

- **Thư mục tool là read-only.** 29 tool trong `/opt/eda` được nén squashfs và mount chỉ đọc. Ghi vào đó sẽ báo `Read-only file system`, đó không phải lỗi. Muốn sửa file của tool thì copy ra ngoài, hoặc nhờ admin (xem `NOTE_ALMA.md` mục 6).
- **Làm việc trong `~`.** Ví dụ `~/projects`, `~/work`. Ổ Linux nhanh hơn nhiều so với `/mnt/e`.
- **`/mnt/e` là ổ E: của Windows.** Trong đó có dữ liệu project. Đọc thì được. Đừng sửa hay xóa nếu chưa hỏi chủ máy.
- Có sẵn `~/icc2_fm_test` làm ví dụ flow Synopsys chạy được: DC, FM, PT, StarRC, FC, TestMAX.

## 8. Kiểm tra nhanh khi nghi máy có vấn đề

| Kiểm tra | Lệnh | Kết quả đúng |
|---|---|---|
| Tool đã mount đủ | `findmnt -t squashfs \| tail -n +2 \| wc -l` | `29` |
| Dung lượng | `df -h /` | Còn vài trăm G trống |
| License Synopsys | `syn_stat` | Có các dòng `Users of ...` |
| Tool có trong PATH | `type innovus dc_shell calibre` | Ra đường dẫn, không có `not found` |
| GUI | `virtuoso &` hoặc `calibredrv &` | Cửa sổ hiện trên Windows |

## 9. Lỗi thường gặp

| Hiện tượng | Nguyên nhân | Cách xử lý |
|---|---|---|
| `command not found`, hoặc VCS/Quantus lỗi license dù trước đó chạy được | Shell không nạp `~/.bashrc` | `source ~/.bashrc`, hoặc dùng `bash -ic` (mục 3) |
| Tool Synopsys báo `SEC-xx` hay không checkout được license | Chưa `_syn_env`, hoặc chưa `syn_start` | Làm theo mục 4 |
| Script batch bị treo, hoặc các lệnh phía sau không chạy | Tool đọc mất stdin | Thêm `</dev/null` |
| `Read-only file system` khi ghi vào `/opt/eda/...` | Thư mục tool là squashfs | Ghi ra `~` |
| Thư mục tool rỗng, tool `not found` | Image squashfs chưa mount | Báo admin. Admin chạy `sudo mount -a` rồi kiểm tra lại mục 8 |
| icc2 in `Error: This script has expired. Please contact Aditya/Amir/Wei-Chih.` | Có từ trước khi squash | Bỏ qua, không ảnh hưởng |
| Genus iSpatial báo sai phiên bản Innovus | Genus 23 không đi được với Innovus 25 | Dùng lệnh `genus` trong `~/bin`. Đừng gọi thẳng binary Innovus 25 |
| `urg` bị segfault | Xung đột sqlite | Dùng `~/bin/urg` (đã đứng trước trong PATH) |
| `wsl` báo `Wsl/Service/0x8007274c` | WSL đang quá tải | Đợi rồi chạy lại. Nếu vẫn lỗi thì `wsl --shutdown` rồi vào lại |
| GUI không hiện | WSLg lỗi | `wsl --shutdown` rồi vào lại |

## 10. Không được làm

- Sửa file license, biến license, hoặc các dòng license trong `~/.bashrc`.
- Sửa MAC hoặc cấu hình mạng.
- Sửa `/etc/fstab`, hoặc umount các thư mục trong `/opt/eda`.
- Ghi, xóa hay di chuyển `~/PDK/` và các tarball VMANAGER2403.
- Sửa hay xóa dữ liệu project trong `/mnt/e`.
- Cài thêm package hệ thống (`dnf install`) khi chưa hỏi chủ máy.

# Xcelium (Cadence)

- **Phiên bản:** `XCELUMMAIN2309` (23.09), `/opt/eda/cadence/XCELUMMAIN2309/tools.lnx86/inca/bin/xrun`.
- **Dùng ở:**
  - S2 và S3: elaborate RTL để làm compiler lint thứ hai (gate G1).
  - S10 (sau này): GLS có SDF.
  - Không có `imc`, nên coverage dùng VCS + URG.

## Lệnh

```bash
xrun -q -elaborate -top sa_top -f files.f -l xrun.log     # trong tb/v2/run_lint.sh
```

## Kết quả

- 0 `*E`, 0 `*W` trên RTL S3 cuối.
- Lỗi cũ L-13 (`*W,STARMT` do `always @(*)` không có tín hiệu nhạy) đã sửa ở S2.

# Nguyên lý hoạt động chi tiết của bộ tăng tốc tích chập `conv_3x3_accel`

`conv_3x3_accel` là khối tăng tốc phần cứng tích hợp với CPU RISC-V đơn chu kỳ qua giao tiếp MMIO (`0x4000_0200` – `0x4000_0224`). Module thực hiện phép tích chập 2 chiều hợp lệ (*valid convolution*, cửa sổ $3 \times 3$, bước nhảy $\text{stride} = 1$, không padding) trên ảnh đầu vào kích thước tối đa $16 \times 16$ pixel, tuân thủ ràng buộc chỉ sử dụng **duy nhất 1 lõi nhân phần cứng** và tự động hóa toàn bộ 4 vòng lặp lồng nhau mà không cần sự can thiệp của CPU trong lúc tính toán.

---

## 1. Kiến trúc tổng thể FSMD và giao tiếp MMIO

Thiết kế áp dụng kiến trúc **FSMD tường minh, tách khối điều khiển (`conv_3x3_ctrl`) khỏi đường dữ liệu (`conv_3x3_accel`):

* **Giao tiếp với CPU qua MMIO:** CPU nạp cấu hình kích thước (`i_img_width`, `i_img_height`), ghi dữ liệu ảnh và hệ số lọc qua các cổng địa chỉ/dữ liệu (`i_img_*`, `i_ker_*`), kích xung khởi chạy một chu kỳ `i_conv_start`, theo dõi trạng thái qua thanh ghi `o_conv_status = {29'b0, err, done, busy}`, và đọc kết quả qua cổng `i_out_addr` / `o_out_data`.
* **Vòng lặp điều khiển – phản hồi (Control ↔ Datapath):**
  * **Datapath gửi 5 cờ trạng thái về `u_ctrl`:** `valid_dims` (kích thước hợp lệ), `kc_last` (hết cột kernel), `kr_last` (hết hàng kernel), `c_last` (hết cột ảnh đầu ra), và `r_last` (hết hàng ảnh đầu ra).
  * **`u_ctrl` xuất 13 tín hiệu điều khiển + cờ `busy` sang Datapath:** Điều phối việc chốt cấu hình (`cfg_load`), xóa/tăng các bộ đếm (`*_clr`, `*_inc`), tích lũy (`accum_en`, `accum_clr`), ghi bộ nhớ đầu ra (`out_we`, `out_idx_clr`), và khóa ghi dữ liệu đầu vào (`busy`).

---

## 2. Hệ thống bộ nhớ cục bộ và cơ chế bảo vệ biên (Phần 3)

Để tránh việc CPU phải truyền từng cặp toán hạng qua bus MMIO ở mỗi phép nhân, bộ tăng tốc tích hợp sẵn 3 mảng nhớ nội bộ cho kích thước ảnh tối đa $16 \times 16$:

| Vùng nhớ | Kích thước & Kiểu dữ liệu | Lý do giới hạn biên địa chỉ | Cơ chế bảo vệ phần cứng |
| :--- | :--- | :--- | :--- |
| **`img_mem [0:255]`** | $256 \times 8\text{-bit}$ không dấu ($[0, 255]$) | Ảnh tối đa $16 \times 16 = 256$ pixel (chỉ số `0..255`). | Chỉ cho phép ghi khi `i_img_we && !busy && (i_img_addr < 32'd256)`. Ngăn CPU ghi đè khi IP đang chạy và chặn lỗi quay vòng địa chỉ (*address aliasing*, ví dụ địa chỉ `256` bị cắt 8 bit thành `0` làm hỏng pixel đầu tiên). |
| **`ker_mem [0:8]`** | $9 \times 8\text{-bit}$ bù 2 có dấu ($[-128, 127]$) | Bộ lọc cố định $3 \times 3 = 9$ hệ số (chỉ số `0..8`). | Chỉ cho phép ghi khi `i_ker_we && !busy && (i_ker_addr < 32'd9)`. Chặn ghi vượt biên mảng (index `9..15`) gây giá trị rác `X` hoặc quay vòng ghi đè (`>= 16`). |
| **`out_mem [0:195]`** | $196 \times 32\text{-bit}$ bù 2 có dấu | Ảnh đầu ra tối đa $(16-2) \times (16-2) = 14 \times 14 = 196$ phần tử (chỉ số `0..195`). | Khi CPU đọc, bộ MUX kiểm tra `i_out_addr < 32'd196`; nếu vượt biên sẽ ép trả về `32'b0`. |

---

## 3. Bộ đếm vòng lặp, con trỏ tịnh tiến và chốt cấu hình (Mục 4 & Mục 6)

Khối thanh ghi tuần tự thực hiện đồng thời 4 vòng lặp lồng nhau của phép tích chập mà **không dùng thêm bất kỳ bộ nhân nào** để tính địa chỉ:

* **Chốt cấu hình lúc khởi chạy:** Khi nhận lệnh `START` hợp lệ (`cfg_load = 1`), 3 thanh ghi 5-bit chốt cứng chiều rộng ảnh `width_q` ($W$) cùng hai chỉ số biên cuối của ảnh đầu ra là `last_c_q = W - 3` (tức $W_{\text{out}} - 1$) và `last_r_q = H - 3` (tức $H_{\text{out}} - 1$). Cơ chế này cô lập phiên chạy hiện tại, đảm bảo nếu CPU vô tình ghi đè thanh ghi MMIO `IMG_WIDTH`/`IMG_HEIGHT` giữa chừng thì phép tính vẫn hoàn tất chính xác.
* **4 thanh ghi đếm tọa độ vòng lặp:**
  * `kc [1:0]` và `kr [1:0]` (vòng lặp trong): Quét tọa độ cột và hàng của ma trận kernel $3 \times 3$. Mỗi thanh ghi dùng 2 bit để biểu diễn giá trị `0, 1, 2`; trạng thái dư `2'b11` bị chặn bởi hai cờ so sánh `kc == 2'd2` và `kr == 2'd2` để quay về `0`.
  * `c [4:0]` và `r [4:0]` (vòng lặp ngoài): Lưu tọa độ cột và hàng của pixel đầu ra $Y[r, c]$ trong miền `0..13`, được so sánh liên tục với `last_c_q` và `last_r_q`.
* **3 thanh ghi con trỏ địa chỉ tịnh tiến:**
  * `img_row_base [7:0]`: Đại diện cho tích $r \times W$. Xóa về `0` khi bắt đầu/kết thúc ảnh và cộng dồn `+width_q` mỗi khi tăng hàng đầu ra `r`.
  * `img_kr_offset [7:0]`: Đại diện cho tích $k_r \times W$. Xóa về `0` khi hết 9 tap kernel và cộng dồn `+width_q` mỗi khi tăng hàng kernel `kr`.
  * `out_idx [7:0]`: Đại diện cho địa chỉ tuyến tính $r \times W_{\text{out}} + c$, đơn giản chỉ tăng `+1` sau mỗi lần ghi kết quả vào `out_mem`.
* **Quy tắc ưu tiên và chốt dữ liệu không xung đột:** Trong khối `always_ff`, nhánh xóa (`*_clr`) luôn đặt trước nhánh tăng (`*_inc` / `accum_en`) để xử lý chính xác các nhịp chuyển biên. Tại chu kỳ `S_STORE`, `out_we` và `accum_clr` cùng bật mức `1`: nhờ phép gán không chặn (`<=`), `out_mem[out_idx]` chốt được giá trị **tổng tích lũy vừa tính xong**, đồng thời `accum` xóa về `32'sd0` và `out_idx` tăng `+1` ngay tại cùng cạnh lên xung clk.

---

## 4. Mạch sinh địa chỉ 0 bộ nhân và lõi MAC duy nhất (Mục 5)

Toàn bộ Mục 5 là **mạch tổ hợp thuần túy**, đóng vai trò tầng thực thi trung tâm nối từ thanh ghi đếm (Mục 4) tới thanh ghi tích lũy `accum` (Mục 6) trong cùng một chu kỳ `S_MAC`:

1. **Sinh địa chỉ đọc ảnh `idx_img [7:0]`:** Sử dụng cây bộ cộng 8-bit `img_row_base + img_kr_offset + {3'b0, c} + {6'b0, kc}`, tương đương về mặt toán học với công thức 2 chiều $(r + k_r) \cdot W + (c + k_c)$ mà không cần phép nhân.
2. **Sinh địa chỉ đọc hệ số `idx_ker [3:0]`:** Quy đổi tọa độ $(k_r, k_c)$ sang chỉ số 1 chiều $3k_r + k_c$ bằng phép dịch trái 1 bit kết hợp phép cộng: `({2'b0, kr} << 1) + {2'b0, kr} + {2'b0, kc}`. Việc mở rộng `kr` từ 2 bit lên 4 bit (`{2'b0, kr}`) **trước khi dịch trái** là bắt buộc để tránh mất bit MSB khi `kr = 2` (`2'b10`).
3. **Đọc toán hạng và nhân có dấu:** Hai dây `cur_pixel_u8` ($[0, 255]$) và `cur_kernel_s8` ($[-128, 127]$) đọc trực tiếp dữ liệu từ `img_mem` và `ker_mem`, đưa vào module `mul_core_u8s8_s32` (lõi nhân tổ hợp dạng *sign-magnitude* tái sử dụng từ Implementation B). Tích 32-bit có dấu `mul_prod_32` (nằm trong $[-32\,640, +32\,385]$) được cộng thẳng vào thanh ghi `accum [31:0]`. Tổng của 9 tích số tối đa chỉ nằm trong $[-293\,760, +291\,465]$ (chiếm 20 bit), đảm bảo thanh ghi `accum` 32-bit có dấu không bao giờ tràn số.
4. **Đường tới hạn tổ hợp (Critical Path):** Vì chuỗi thao tác `Bộ đếm -> Cộng địa chỉ -> Đọc RAM -> Lõi nhân -> Bộ cộng accum` diễn ra hoàn toàn tổ hợp trong 1 chu kỳ, đây chính là đường trễ dài nhất quyết định tần số hoạt động tối đa ($F_{\max}$) của hệ thống.

---

## 5. Chu trình hoạt động khép kín theo từng chu kỳ xung nhịp

Một phiên thực thi tích chập hoàn chỉnh diễn ra qua 4 giai đoạn nối tiếp nhau giữa phần mềm hợp ngữ RISC-V và máy trạng thái  (`S_IDLE`, `S_MAC`, `S_STORE`, `S_DONE`) của `conv_3x3_ctrl`:

1. **Nạp dữ liệu & Cấu hình (`S_IDLE` hoặc `S_DONE`):** Khi `busy == 0`, CPU dùng lệnh `sw` ghi $W, H$ vào `IMG_WIDTH` / `IMG_HEIGHT`, nạp 9 hệ số vào `ker_mem[0:8]` và nạp toàn bộ pixel ảnh vào `img_mem[0:255]`.
2. **Kích hoạt & Kiểm tra biên (`START` Handshake):** CPU ghi `1` vào `CONV_CTRL`, tạo xung đơn chu kỳ `i_conv_start = 1`.
   * **Nếu $W$ hoặc $H$ nằm ngoài đoạn $[3, 16]$ (`valid_dims == 0`):** FSM từ chối chạy, giữ `state = S_IDLE`, giữ `o_busy = 0`, và bật đồng thời `o_done = 1`, `o_err = 1` ngay trong 1 chu kỳ để phần mềm phát hiện lỗi và thoát vòng lặp chờ tức thì.
   * **Nếu kích thước hợp lệ (`valid_dims == 1`):** `cfg_load` chốt cấu hình, toàn bộ bộ đếm và `accum` được xóa về `0`, FSM chuyển sang `S_MAC`, bật `o_busy = 1` (khóa cổng ghi `img_mem`/`ker_mem`) và hạ `o_done = 0, o_err = 0`.
3. **Vòng lặp tính toán tự trị (`S_MAC` $\leftrightarrow$ `S_STORE`):**
   * **9 chu kỳ `S_MAC`:** Lần lượt duyệt 9 cặp $(k_r, k_c)$ từ `(0,0)` đến `(2,2)`, nhân và cộng dồn 9 tích vào `accum`. Khi `kc == 2 && kr == 2`, bộ đếm kernel đặt lại về `0` và FSM chuyển sang `S_STORE`.
   * **1 chu kỳ `S_STORE`:** Lưu tổng `accum` vào `out_mem[out_idx]`, tăng `out_idx + 1`, xóa `accum` về `0` và dịch tọa độ đầu ra `(r, c)` sang pixel kế tiếp. Nếu chưa hết ảnh (`!(c_last && r_last)`), FSM quay lại `S_MAC`; ngược lại, khi đã ghi xong pixel cuối cùng ở góc dưới bên phải, FSM chuyển sang `S_DONE`.
4. **Hoàn tất và trả kết quả (`S_DONE`):** FSM hạ `o_busy = 0` (mở khóa ghi cho tác vụ mới) và giữ `o_done = 1`. CPU đọc thanh ghi `CONV_STATUS` thấy bit `DONE == 1`, sau đó lần lượt ghi chỉ số vào `OUT_ADDR` và đọc từng kết quả 32-bit có dấu từ `OUT_DATA` về bộ nhớ dữ liệu (DMEM).

---

## 6. Đặc tính hiệu năng và tối ưu hóa phần cứng

* **Độ trễ tính toán cố định (Deterministic Latency):** Với ảnh đầu vào $H \times W$, số pixel đầu ra là $N_{\text{out}} = (H - 2)(W - 2)$. Mỗi pixel đầu ra tiêu tốn đúng **10 chu kỳ** (9 chu kỳ `S_MAC` + 1 chu kỳ `S_STORE`), cộng thêm **1 chu kỳ** chuyển trạng thái cuối sang `S_DONE`:

  $$T_{\text{compute}} = 10 \cdot (H - 2)(W - 2) + 1 \text{ (chu kỳ)}$$

  Cụ thể, phần cứng nội tại mất **361 chu kỳ** cho ảnh $8 \times 8$ ($N_{\text{out}} = 36$) và **1.961 chu kỳ** cho ảnh $16 \times 16$ ($N_{\text{out}} = 196$) — hoàn toàn độc lập với giá trị hay dấu của dữ liệu ảnh và bộ lọc.
* **Giảm mạnh chi phí giao tiếp MMIO:** Thay vì CPU phải thực hiện hàng loạt giao dịch MMIO cho mỗi phép nhân đơn lẻ như Implementation B (tốn 1.944 giao dịch MMIO cho ảnh $8 \times 8$), ở kiến trúc này CPU chỉ nạp dữ liệu đầu vào một lần, phát duy nhất một xung `START`, và đọc kết quả đầu ra một lần (giảm xuống còn 343 giao dịch MMIO cho ảnh $8 \times 8$), đồng thời giải phóng hoàn toàn CPU trong suốt thời gian bộ tăng tốc xử lý.
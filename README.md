# ✦ Pura3D — Tweak Jailbreak Tái Hiện Huawei Pura 90 3D Dynamic Photo & 3D Object Scanner cho iPhone

**Pura3D v1.0.0** (`com.pura3d.tweak`) là Jailbreak Tweak toàn diện tái hiện hệ thống **Huawei Pura 90 XMAGE 3D Dynamic Photos**, **chuyển dịch góc nhìn chiều sâu thời gian thực (Depth-Based Perspective Shift / Parallax)**, và **Quét & Dựng Mô Hình Vật Thể 3D (3D Scanning / Modeling)** ngay trong **Camera**, **Ảnh (Photos)** và **Màn hình khóa (LockScreen)** của iPhone.

- **Tương thích iOS:** **iOS 7.0** đến **iOS 27.2 beta 1 – beta 2**
- **Hỗ trợ đủ 3 chế độ Jailbreak:** **Rootful (`iphoneos-arm`)** · **Rootless (`iphoneos-arm64`)** · **RootHide (`iphoneos-arm64e`)**
- **Hỗ trợ mọi trình quản lý gói:** **Sileo · Zebra · Cydia · Saily**

---

## 📦 Thêm Repo vào Sileo, Zebra, Cydia, Saily (1 chạm)

<p align="center">
  <a href="https://Hasu-01e.github.io/REPO/add/sileo.html">
    <img src="https://img.shields.io/badge/Add%20to-Sileo-20A8CC?style=for-the-badge&logo=apple&logoColor=white" alt="Add to Sileo">
  </a>
  <a href="https://Hasu-01e.github.io/REPO/add/zebra.html">
    <img src="https://img.shields.io/badge/Add%20to-Zebra-22252E?style=for-the-badge&logo=apple&logoColor=white" alt="Add to Zebra">
  </a>
  <a href="https://Hasu-01e.github.io/REPO/add/cydia.html">
    <img src="https://img.shields.io/badge/Add%20to-Cydia-8C5C34?style=for-the-badge&logo=apple&logoColor=white" alt="Add to Cydia">
  </a>
  <a href="https://Hasu-01e.github.io/REPO/add/saily.html">
    <img src="https://img.shields.io/badge/Add%20to-Saily-1DB954?style=for-the-badge&logo=apple&logoColor=white" alt="Add to Saily">
  </a>
</p>

**URL nguồn APT thủ công (dùng chung cho cả Rootful, Rootless & RootHide):**
```text
https://Hasu-01e.github.io/REPO/
```

| Trình quản lý gói | Liên kết URL Scheme gốc |
| --- | --- |
| **Sileo** | `sileo://source/https://Hasu-01e.github.io/REPO/` |
| **Zebra** | `zbra://sources/add/https://Hasu-01e.github.io/REPO/` |
| **Cydia** | `cydia://url/https://cydia.saurik.com/api/share#?source=https://Hasu-01e.github.io/REPO/` |
| **Saily** | `apt-repo://https://Hasu-01e.github.io/REPO/` |

---

## 📱 Ma trận tương thích iOS 7.0 – iOS 27.2 beta 1–2

| Chế độ Jailbreak | Kiến trúc APT | Phạm vi iOS | Công cụ hỗ trợ | Đường dẫn Runtime |
| --- | --- | --- | --- | --- |
| **Rootful** | `iphoneos-arm` (`armv7` / `arm64` / `arm64e`) | **iOS 7.0 – iOS 16.x** | Pangu, TaiG, Yalu, Electra, unc0ver, checkra1n, palera1n rootful | `/` |
| **Rootless** | `iphoneos-arm64` (`arm64` / `arm64e`) | **iOS 15.0 – iOS 27.2 beta 2** | Dopamine, palera1n rootless, XinaA15, NathanLR, ElleKit | `/var/jb` (`ROOT_PATH_NS`) |
| **RootHide** | `iphoneos-arm64e` (`arm64` / `arm64e`) | **iOS 15.0 – iOS 27.2 beta 2** | Dopamine-roothide, RootHide Bootstrap (`libroothide`) | `jbroot(...)` |

> **An toàn xuyên suốt 21 thế hệ iOS (iOS 7 → iOS 27.2 beta 2):**
> - Mọi framework sau iOS 7 (`Metal`, `SceneKit`, `ModelIO`, `Photos`, `PhotosUI`, `Vision`, `ARKit`, `UniformTypeIdentifiers`) đều được **weak-link** và gọi bằng runtime lookup an toàn, tuyệt đối không crash `dyld` trên iOS 7–14.
> - Giao diện nổi tự nhận diện **Liquid Glass (`UIGlassEffect`)** gốc trên **iOS 26.0 – iOS 27.2 beta 2**, `UIBlurEffect` trên **iOS 8–18**, và kính mờ tối trên **iOS 7**.

---

## ✨ Hệ sinh thái tính năng Huawei Pura 90 3D

### 1. ✦ Chụp 3D Dynamic Photo ngay trong Camera gốc (`P3DCameraHooks.x`)
- Thanh điều khiển **Pura 90 XMAGE nổi** (`[ ✦ 3D Dynamic | ⬡ 3D Scan | ⚙ ]`) kéo thả tự do trong Camera (`CAMViewfinderViewController` iOS 9–27.2 & `PLCameraView` iOS 7–8).
- Khi bật **3D Dynamic**, mỗi bức ảnh chụp sẽ tự động được trích xuất bản đồ chiều sâu (từ cảm biến phần cứng hoặc AI/Monocular), lưu vào kho Spatial Vault và hiện nút **`✦ Xem ảnh 3D ➔`** tức thì.

### 2. 🌀 Động cơ Depth-Based Perspective Shift 60/120Hz (`P3DMetalParallaxView` & `P3DLayerParallaxView`)
- **GPU Metal Parallax Occlusion Mapping (POM — iOS 8–27.2):** Ray-Marching **20 bước + 4 bước tinh chỉnh nhị phân (binary refinement)** biên dịch shader MSL trực tiếp tại runtime — tạo hiệu ứng tách lớp nổi khối chân thực, không rách viền hay kéo giãn giả tạo.
- **Ánh sáng & Đổ bóng động theo góc nghiêng (XMAGE Dynamic Lighting):** Tính pháp tuyến 3D trực tiếp từ bản đồ chiều sâu trong fragment shader, giúp ánh sáng lướt theo tư thế chủ thể khi nghiêng máy, kèm **Xóa phông chiều sâu (Depth Bokeh)** và **Ánh viền 3D Holographic Rim**.
- **5 chế độ chuyển động 3D:** `Gyro Live` (con quay hồi chuyển có tự cân bằng tâm), `3D Orbit` (xoay quỹ đạo lập thể), `3D Wiggle` (lắc lập thể), `Vertigo Dolly-Zoom` (phóng chiều sâu điện ảnh), và `Chạm kéo` (kiểm tra góc nhìn bằng tay).
- **Fallback mượt mà cho iOS 7.0 (`P3DLayerParallaxView`):** Tách ảnh thành 4 mặt phẳng chiều sâu CoreAnimation `CATransform3D` (`m34`) có mép hòa trộn mềm mượt mà ngay cả trên iPhone 4S/5/5S chạy iOS 7!

### 3. 🧠 Động cơ Chiều Sâu 4 Tầng Tự Động (`P3DDepthEngine`)
1. **Tầng 1 — Phần cứng LiDAR / Portrait Disparity (`iOS 11+`):** Đọc trực tiếp dữ liệu chiều sâu `kCGImageAuxiliaryDataTypeDisparity` / `Depth` / `PortraitEffectsMatte` nhúng trong ảnh Chân dung & HEIC/JPEG hoặc `AVDepthData`/`ARFrame`.
2. **Tầng 2 — Vision Subject Segmentation (`iOS 13 – 27.2`):** Tự gọi `VNGenerateForegroundInstanceMaskRequest` (iOS 17+), `VNGeneratePersonSegmentationRequest` (iOS 15+) hoặc `Attention Saliency` (iOS 13+) để tách chủ thể sắc nét kết hợp địa hình chiều sâu.
3. **Tầng 3 — Stereo Optical Flow:** Tái tạo chiều sâu từ cặp ảnh dịch chuyển góc nhỏ cho iPhone 1 camera.
4. **Tầng 4 — Monocular Multi-Cue Guided Filter (`iOS 7.0+`):** Thuật toán thuần C + `Accelerate` kết hợp độ nét Laplacian, độ nổi bật màu sắc và bộ lọc song phương dẫn hướng theo biên ảnh (Cross-Bilateral) giúp **mọi bức ảnh 2D bất kỳ trong Thư viện Ảnh** đều biến thành ảnh 3D Dynamic trong tích tắc!

### 4. ⬡ Studio Quét & Dựng Mô Hình Vật Thể 3D (`P3DScannerController` · `P3DMeshBuilder` · `P3DModelViewerController`)
- **Quét Vật Thể 360° (Mọi đời iPhone — KHÔNG cần LiDAR):** Vòng radar 18 phân khu dẫn hướng bằng con quay hồi chuyển (`CMMotionManager`) tự động chụp các góc khi bạn đi quanh vật thể rồi dựng vỏ mô hình 3D khép kín có bản đồ màu.
- **Chụp 1-Chạm 3D Relief:** Biến bất kỳ vật thể hay bức ảnh nào thành tượng nổi 3D (có tùy chọn đóng khối mặt sau Watertight để in 3D / xem AR).
- **LiDAR Pro Live Mesh (`iOS 13.4+` trên iPhone Pro có LiDAR):** Dựng lưới 3D thực từ `ARMeshAnchor` của ARKit.
- **Trình xem mô hình 3D tương tác:** SceneKit 3-point studio lighting (iOS 8–27.2) & CoreGraphics 3D Projection (iOS 7) với 4 chế độ hiển thị (**Thực tế · Hologram · Lưới Wireframe · Đám mây điểm**) + tự xoay 360°.

### 5. 🔒 Hình nền Màn hình khóa 3D & Xuất đa định dạng (`P3DLockScreenHooks.x` · `P3DExporter`)
- **Màn hình khóa 3D Parallax (SpringBoard):** Hỗ trợ đủ `CSCoverSheetViewController` (iOS 13–27.2), `SBDashBoardViewController` (iOS 10–12), `SBLockScreenViewController` (iOS 7–9). Đặt nền ngay từ Photos/Camera không cần Respring, tự tạm dừng khi khóa màn hình hoặc bật Nguồn điện thấp.
- **Xuất tệp chuyên nghiệp:**
  - **Apple AR Quick Look (`.usdz`)** (iOS 12+ qua ModelIO)
  - **Wavefront 3D (`.obj` + `.mtl` + Texture `.png`)** (mở trên Blender, Cinema4D, macOS Preview)
  - **Stanford Point Cloud & Mesh (`.ply`)**
  - **Video 3D Dynamic `.mp4` 60FPS / 30FPS** lưu thẳng vào Thư viện Ảnh để chia sẻ TikTok, Instagram, Facebook, Zalo!

---

## 🚀 Đưa lên GitHub & Tự động xuất bản APT Repo (Sileo / Zebra / Cydia / Saily)

1. **Tạo repository mới trên GitHub** (ví dụ: `ten-cua-ban/pura3d-repo`).
2. *(Tùy chọn)* Chạy lệnh sau tại máy cá nhân để gắn sẵn tên GitHub của bạn vào README & toàn bộ đường dẫn repo:
   ```bash
   python scripts/configure_repo.py <ten-github-cua-ban> <ten-repo>
   ```
3. **Đẩy toàn bộ thư mục dự án lên nhánh `main`** trên GitHub.
4. Vào **Settings → Pages → Build and deployment → Source** chọn **GitHub Actions**.
5. GitHub Actions (`.github/workflows/build-and-deploy.yml`) sẽ **tự động**:
   - Biên dịch trọn bộ 3 tệp `.deb`: **Rootful (`iphoneos-arm`)**, **Rootless (`iphoneos-arm64`)**, **RootHide (`iphoneos-arm64e`)**.
   - Tạo biểu tượng, banner và chỉ mục APT (`Packages`, `Packages.gz`, `Packages.bz2`, `Packages.xz`, `Release`) rồi xuất bản lên `https://<ten-github>.github.io/<ten-repo>/`.
   - Khi đẩy tag (vd: `git tag v1.0.0 && git push --tags`), tự động tạo **GitHub Release** đính kèm đủ 3 gói `.deb`.

---

## 🛠 Biên dịch thủ công bằng Theos (macOS / Linux)

```bash
# 0. Tạo ảnh icon & banner
python3 scripts/generate_assets.py

# 1. Rootful (iphoneos-arm | iOS 7.0 -> iOS 16.x)
make clean && make package FINALPACKAGE=1

# 2. Rootless (iphoneos-arm64 | iOS 15.0 -> iOS 27.2 beta 2)
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=rootless

# 3. RootHide (iphoneos-arm64e | iOS 15.0 -> iOS 27.2 beta 2)
make clean && make package FINALPACKAGE=1 THEOS_PACKAGE_SCHEME=roothide

# 4. Cập nhật chỉ mục APT trong repo/
mkdir -p repo/debs && cp packages/*.deb repo/debs/
python3 scripts/generate_repo.py
```

---

## 🧭 Cách sử dụng sau khi cài đặt

1. **Trong Camera:** Chạm **`✦ 3D Dynamic`** trên thanh nổi XMAGE rồi chụp ảnh bình thường, hoặc chạm **`⬡ 3D Scan`** để quét vật thể 3D 360° / LiDAR.
2. **Trong Ảnh (Photos):** Mở toàn màn hình bất kỳ ảnh nào → chạm nút **`✦ 3D Ảnh`** ở góc dưới để trải nghiệm chiều sâu 3D ngay lập tức, chuyển sang **Mô hình 3D**, **Xuất MP4 60FPS**, hoặc **Đặt làm Hình nền Màn hình khóa 3D**.
3. **Trong Cài đặt iOS:** Vào **Cài đặt → Pura3D** (hoặc chạm nút **`⚙`** ngay trên thanh nổi trong Camera / Photos) để tinh chỉnh chiều sâu, độ nhạy Gyro, ánh sáng XMAGE và kho ảnh 3D đã lưu.

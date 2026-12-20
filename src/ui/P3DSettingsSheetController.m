#import "P3DSettingsSheetController.h"
#import "P3DPrefs.h"
#import "P3DSpatialStore.h"
#import "P3DStudioOverlayController.h"
#import "P3DScannerController.h"
#import "P3DCompat.h"

@interface P3DSettingsSheetController ()
@property (nonatomic, strong) NSArray<P3DSpatialRecord *> *savedRecords;
@end

@implementation P3DSettingsSheetController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        self.title = @"Pura3D Studio";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = P3DColorHex(0x0A0D17, 1.0);
    self.tableView.backgroundColor = P3DColorHex(0x0A0D17, 1.0);
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.10];

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Đóng"
                                                                             style:UIBarButtonItemStyleDone
                                                                            target:self
                                                                            action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Quét 3D"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openScannerTapped)];
    self.savedRecords = [[P3DSpatialStore shared] allRecords];
}

- (void)closeTapped {
    [[P3DPrefs shared] synchronizeAndNotify];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)openScannerTapped {
    P3DScannerController *scanner = [[P3DScannerController alloc] init];
    [self presentViewController:scanner animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 5;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"KÍCH HOẠT TÍNH NĂNG PURA 90 3D";
        case 1: return @"HIỆU ỨNG CHIỀU SÂU & ÁNH SÁNG XMAGE";
        case 2: return @"QUÉT & DỰNG MÔ HÌNH 3D";
        case 3: return [NSString stringWithFormat:@"KHO ẢNH 3D DYNAMIC ĐÃ LƯU (%lu)", (unsigned long)self.savedRecords.count];
        default: return @"HỆ THỐNG & HÌNH NỀN KHÓA 3D";
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case 0: return 5;
        case 1: return 6;
        case 2: return 4;
        case 3: return MAX((NSInteger)1, (NSInteger)MIN((NSUInteger)8, self.savedRecords.count));
        default: return 3;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *reuse = [NSString stringWithFormat:@"cell_%ld_%ld", (long)indexPath.section, (long)indexPath.row];
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    }
    cell.backgroundColor = P3DColorHex(0x131929, 1.0);
    cell.textLabel.textColor = [UIColor whiteColor];
    cell.detailTextLabel.textColor = P3DColorHex(0x8FA3C7, 1.0);
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    P3DPrefs *p = [P3DPrefs shared];

    if (indexPath.section == 0) {
        NSArray *titles = @[@"Bật Pura3D Toàn Hệ Thống", @"Nút Pura 90 3D trong Camera", @"Nút 3D Dynamic trong Ảnh (Photos)", @"Tự động gợi ý 3D cho Ảnh chân dung", @"Hình nền Màn hình khóa 3D Parallax"];
        BOOL vals[5] = { p.enabled, p.enableCameraMode, p.enablePhotos3DViewer, p.autoActivate3DInPhotos, p.enableLockScreen3DWallpaper };
        cell.textLabel.text = titles[indexPath.row];
        cell.accessoryView = [self makeSwitch:vals[indexPath.row] tag:100 + indexPath.row];
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"Cường độ chiều sâu: %.2fx", p.depthIntensity];
            cell.accessoryView = [self makeSlider:p.depthIntensity min:0.2 max:2.5 tag:200];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = [NSString stringWithFormat:@"Độ nhạy Con quay (Gyro): %.2fx", p.gyroSensitivity];
            cell.accessoryView = [self makeSlider:p.gyroSensitivity min:0.3 max:2.5 tag:201];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Ánh sáng & Đổ bóng động theo góc nghiêng";
            cell.accessoryView = [self makeSwitch:p.enableDynamicLighting tag:202];
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"Xóa phông chiều sâu (XMAGE Depth Bokeh)";
            cell.accessoryView = [self makeSwitch:p.enableDepthBokeh tag:203];
        } else if (indexPath.row == 4) {
            cell.textLabel.text = @"Ánh viền 3D Holographic Rim";
            cell.accessoryView = [self makeSwitch:p.enableEdgeGlow tag:204];
        } else {
            cell.textLabel.text = @"Đảo ngược trục nghiêng Parallax";
            cell.accessoryView = [self makeSwitch:p.invertParallaxAxis tag:205];
        }
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            cell.textLabel.text = [NSString stringWithFormat:@"Độ phân giải lưới 3D: %ld×%ld", (long)p.meshResolution, (long)p.meshResolution];
            cell.accessoryView = [self makeSlider:(float)p.meshResolution min:48 max:176 tag:300];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Ưu tiên cảm biến LiDAR (iPhone Pro)";
            cell.detailTextLabel.text = P3DHasLiDARSupport() ? @"Thiết bị có LiDAR phần cứng" : @"Tự dùng chế độ Quét 360° không cần LiDAR";
            cell.accessoryView = [self makeSwitch:p.preferLiDARWhenAvailable tag:301];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"Đóng khối mặt sau mô hình 3D (Watertight)";
            cell.accessoryView = [self makeSwitch:p.closeBackShell tag:302];
        } else {
            cell.textLabel.text = @"Xuất Video 3D Dynamic MP4 60FPS";
            cell.accessoryView = [self makeSwitch:p.exportAnimatedVideo60FPS tag:303];
        }
    } else if (indexPath.section == 3) {
        if (self.savedRecords.count == 0) {
            cell.textLabel.text = @"Chưa có ảnh 3D nào được lưu";
            cell.detailTextLabel.text = @"Chụp 3D Dynamic trong Camera hoặc mở bất kỳ ảnh nào trong Photos";
        } else {
            P3DSpatialRecord *rec = self.savedRecords[indexPath.row];
            cell.textLabel.text = [NSString stringWithFormat:@"✦ Ảnh 3D (%@)", rec.depthSourceLabel ?: @"3D"];
            NSDate *dt = [NSDate dateWithTimeIntervalSince1970:rec.createdAt];
            NSDateFormatter *df = [[NSDateFormatter alloc] init];
            df.dateStyle = NSDateFormatterShortStyle;
            df.timeStyle = NSDateFormatterShortStyle;
            cell.detailTextLabel.text = [df stringFromDate:dt];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
    } else {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"Môi trường Runtime";
            cell.detailTextLabel.text = P3DSystemSummary();
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"Gỡ Hình nền Màn hình khóa 3D";
            cell.textLabel.textColor = P3DColorHex(0xFFD166, 1.0);
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        } else {
            cell.textLabel.text = @"Khôi phục cài đặt mặc định";
            cell.textLabel.textColor = P3DColorHex(0xFF6B6B, 1.0);
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        }
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 3 && indexPath.row < (NSInteger)self.savedRecords.count) {
        P3DSpatialRecord *rec = self.savedRecords[indexPath.row];
        P3DStudioOverlayController *studio = [[P3DStudioOverlayController alloc] initWithSpatialRecord:rec];
        [self presentViewController:studio animated:YES completion:nil];
    } else if (indexPath.section == 4 && indexPath.row == 1) {
        [[P3DSpatialStore shared] clearLockScreenWallpaper];
        P3DShowToast(@"Đã gỡ Hình nền Màn hình khóa 3D.");
    } else if (indexPath.section == 4 && indexPath.row == 2) {
        [[P3DPrefs shared] resetToDefaults];
        [self.tableView reloadData];
        P3DShowToast(@"Đã khôi phục cài đặt mặc định Pura3D.");
    }
}

- (UISwitch *)makeSwitch:(BOOL)on tag:(NSInteger)tag {
    UISwitch *sw = [[UISwitch alloc] init];
    sw.on = on;
    sw.tag = tag;
    sw.onTintColor = P3DColorHex(0x0A84FF, 1.0);
    [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (UISlider *)makeSlider:(float)val min:(float)min max:(float)max tag:(NSInteger)tag {
    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(0, 0, 128, 30)];
    sl.minimumValue = min;
    sl.maximumValue = max;
    sl.value = val;
    sl.tag = tag;
    sl.minimumTrackTintColor = P3DColorHex(0xFFD166, 1.0);
    [sl addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
    return sl;
}

- (void)switchChanged:(UISwitch *)sw {
    P3DPrefs *p = [P3DPrefs shared];
    switch (sw.tag) {
        case 100: p.enabled = sw.on; break;
        case 101: p.enableCameraMode = sw.on; break;
        case 102: p.enablePhotos3DViewer = sw.on; break;
        case 103: p.autoActivate3DInPhotos = sw.on; break;
        case 104: p.enableLockScreen3DWallpaper = sw.on; break;
        case 202: p.enableDynamicLighting = sw.on; break;
        case 203: p.enableDepthBokeh = sw.on; break;
        case 204: p.enableEdgeGlow = sw.on; break;
        case 205: p.invertParallaxAxis = sw.on; break;
        case 301: p.preferLiDARWhenAvailable = sw.on; break;
        case 302: p.closeBackShell = sw.on; break;
        case 303: p.exportAnimatedVideo60FPS = sw.on; break;
        default: break;
    }
    [p synchronizeAndNotify];
}

- (void)sliderChanged:(UISlider *)sl {
    P3DPrefs *p = [P3DPrefs shared];
    if (sl.tag == 200) p.depthIntensity = sl.value;
    else if (sl.tag == 201) p.gyroSensitivity = sl.value;
    else if (sl.tag == 300) p.meshResolution = (NSInteger)roundf(sl.value / 16.0f) * 16;
    [p synchronizeAndNotify];
    [self.tableView reloadData];
}

@end

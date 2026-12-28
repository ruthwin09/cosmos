# COSMOS

[Staff access, image matching, Firebase and release setup](docs/RELEASE.md)

Single-store cosmetics ordering for Android and iOS, with a shared web desk for shop staff and drivers. Orders are cash on delivery. Drivers open external Google Maps with the destination address. Customers see a text timeline and a delivery code.

## Windows demo

Install Git, Node 24, Flutter with Dart 3.10 or later and Android Studio with an emulator. In PowerShell, use a new folder.

```powershell
git clone https://github.com/ruthwin09/cosmos.git D:\cosmos
Set-Location D:\cosmos
.\setup.ps1
```

The script installs dependencies, tests the API, builds the staff dashboard, prepares mobile runners if Flutter is on PATH and starts a loopback-only demo. If the machine blocks PowerShell scripts, the equivalent commands are below. The demo resets on restart. Use sample details only.

```powershell
npm.cmd install
npm.cmd test
npm.cmd --prefix web install
npm.cmd --prefix web run build
npm.cmd run demo
```

Open [the staff desk](http://127.0.0.1:5000) in two separate tabs. Sign in as admin and driver separately. All demo accounts use `cosmos-demo`.

| Role | Demo phone | Where |
|---|---|---|
| Admin | 9000000001 | Browser |
| Shop owner | 9000000004 | Browser |
| Driver | 9000000002 | Browser |
| Customer | 9000000003 | Flutter app |

In a second PowerShell terminal with an Android emulator running, use the following commands.

```powershell
Set-Location D:\cosmos\mobile
dart bootstrap.dart
flutter pub get
flutter devices
flutter run
```

The bootstrap script generates missing Android and iOS folders from your installed Flutter templates. It preserves existing runners. Android debug builds use the emulator host alias 10.0.2.2 by default. For a USB Android device run `adb reverse tcp:5000 tcp:5000` and `flutter run --dart-define=API_URL=http://127.0.0.1:5000`. For iOS use macOS, Xcode, an appropriate Apple development team and an HTTPS API URL. Use your own identifiers, launcher art and signing keys before distribution.

## Walkthrough

1. In the app, sign in under Account, choose a shade and add it to the bag. Use a fictional street and PIN 577001. Cash payable includes the configured delivery fee.
2. In Orders, accept and pack the order. Assign Kiran. Counter sales in Inventory cannot use the reserved quantity.
3. On the driver desk, use Navigate or Call. Confirm pickup and mark arrival. Ask for the customer's code only at handover. Confirm cash and submit the code.
4. In the admin Cash tab, confirm the driver handed over the cash. The total shown is for the current page. A failed delivery should be recorded only once goods are back at the store.

## Inventory

Use the CSV template under Inventory. The first worksheet of an XLSX file can use the same headings, in this order.

```csv
sku,name,brand,variant,category,rupees,barcode,batch,stock,expiry,image
LIP-01,Velvet Lipstick,COSMOS,Rose,Lips,299,1234567890123,A1,15,2029-05-31,
```

Format SKU and barcode columns as text. Image is an optional HTTPS URL. Stock is the physical count including reserved units, not an increment. Use one row per SKU per import. For additional batches of an SKU, import separately. Existing batches are replaced by batch ID. Batches of 100 rows commit independently. Check prior progress before retrying. A stock export includes reserved and active fields for reporting and may have multiple rows per SKU. Keep the original inventory backup before importing.

## Render and Atlas

Use render.yaml for a single Node service serving the API and built web dashboard. Set MONGODB_URI to a dedicated MongoDB Atlas database supporting transactions. Allow Render outbound addresses on Atlas. Set ADMIN_PHONE to ten digits, ADMIN_PASSWORD to a unique strong password and CLIENT_URL to the HTTPS origin of the desk. Configure secrets in Render, never in source. The first run provisions the administrator if the phone is unused. Changing the environment password does not rotate an existing account password.

Check /health, sign in, configure PIN codes, store phone, rupee fees, order minimum and estimate. Authorise staff Google accounts, import products, then enable orders. A new production database starts closed. Build against the final API origin with no trailing slash.

```sh
cd mobile
dart bootstrap.dart
flutter pub get
flutter run --dart-define=API_URL=https://your-service.onrender.com
```

## Validation and release gaps

The local Node suite uses the in-memory adapter and includes a synthetic 10,000-SKU case. Run npm test at the root and npm run build in web after installing dependencies. GitHub Actions is configured to repeat these steps and build an emulator debug APK. Check the Actions result before using any build.

This is a development version. Test Atlas concurrency, slow networks, Render cold starts, spreadsheet imports, real devices, accessibility and release signing before accepting live orders. The web desk uses Socket.IO with polling fallback. The Flutter orders view polls every 12 seconds while open. Customer sessions and bags are in memory. The current login uses phone and password without SMS verification. Firebase push requires separate configuration. No POS sync, automated reservation expiry or production password recovery are configured. Review privacy, tax receipts and staff account lifecycle before launch. Full-text search and variant grouping across pages need testing with the store's real catalogue.

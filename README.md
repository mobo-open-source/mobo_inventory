# Mobo Inventory

![Flutter](https://img.shields.io/badge/Flutter-%2302569B.svg?style=for-the-badge&logo=Flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-000000?style=for-the-badge&logo=ios&logoColor=white)
![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg?style=for-the-badge)


Mobo Inventory is a mobile app for Odoo's Inventory. It helps warehouse teams look up products, count stock, move goods and refill what runs low from a phone, connected directly to your own Odoo server. It is built with Flutter for Android and iOS.

##  Key Features

###  Products & Stock
- **Find Products**: Search by name, by voice or by scanning a barcode, and filter or group the results.
- **Product Details**: See prices, stock and stock per location, and create or edit products with photos and taxes.
- **Barcode and QR Labels**: Show, print or share the code of a product.
- **Stock Counts**: Count products per location and apply the difference in Odoo.
- **Move History**: Follow every stock move, with filters and groups.

###  Transfers & Logistics
- **Internal Transfers**: Create, edit, validate or cancel transfers between locations.
- **Receipts and Deliveries**: Follow incoming and outgoing goods by status.
- **Warehouses and Locations**: Look through the warehouses and locations of your companies.

###  Replenishment
- **Reordering Rules**: Change the minimum, the maximum and the quantity to order.
- **Order or Automate**: Order what is needed now, or let Odoo order it automatically.
- **Snooze**: Hide a rule until a later date.

###  Manufacturing
- **Production Overview**: See the manufacturing orders, grouped and filtered by status or date.

###  Security & User Experience
- **App Lock**: Ask for the fingerprint, face or phone PIN before the app opens.
- **Two-Factor Authentication (2FA)**: Sign in with the codes of your authenticator app.
- **User Access Control**: The app follows the access rights of the user in Odoo.
- **Switch Account**: Swap between several Odoo accounts and databases.
- **Multi-Company Support**: Work in one company or in several at once.
- **Saved Lists**: Warehouses, locations, receipts, deliveries and manufacturing orders stay readable without a connection.
- **Dark Mode**: A dark theme for the whole app.

##  Screenshots



<div>
  <img src="assets/git/1.png" width="200" height="500" style="margin:8px;" />
  <img src="assets/git/2.png" width="200" height="500" style="margin:8px;" />
  <img src="assets/git/3.png" width="200" height="500" style="margin:8px;" />
  <img src="assets/git/4.png" width="200" height="500" style="margin:8px;" />
</div>


##  Technology Stack

- **Framework**: Flutter (Dart)
- **State Management**: Provider
- **Navigation**: GoRouter
- **Backend Integration**: Odoo JSON-RPC (`odoo_rpc`)
- **Local Storage**: Isar, Shared Preferences and Flutter Secure Storage
- **Authentication**: Odoo sessions and Local Auth (biometrics)
- **Scanning and Printing**: Mobile Scanner, PDF and Printing

##  Supported Odoo Versions

- **Odoo 16 to 20** (Community & Enterprise)

The Inventory app has to be installed on the server. The Manufacturing app is only needed for the manufacturing orders.

##  Permissions

The app may ask for:

- **Camera**: to scan barcodes and take photos
- **Microphone**: to search by voice
- **Photos**: to choose a picture for a product or your profile
- **Fingerprint or Face ID**: for the app lock

##  Getting Started

### Prerequisites
- Flutter SDK (Latest Stable) with Dart `^3.9.2`
- An Odoo server (version 16 to 20) with the Inventory app
- Android Studio or VS Code

### Installation

1. **Clone the repository**
   ```bash
   git clone https://github.com/mobo-open-source/mobo_inventory.git
   cd mobo_inventory
   ```

2. **Install dependencies**
   ```bash
   flutter pub get
   ```

3. **Run the application**
   ```bash
   flutter run
   ```

The generated Isar files are part of the repository. Create them again only after changing an Isar model:

```bash
dart run build_runner build --delete-conflicting-outputs
```

### Build Release

```bash
flutter build apk --release
flutter build ios --release
```

Android release builds are signed when `android/key.properties` names your keystore. Without that file they stay unsigned.

##  Usage

To get started with Mobo Inventory:

1. **Open the App**: Launch Mobo Inventory on your mobile device.
2. **Setup Server**: Enter your Odoo server URL.
3. **Select Database**: Choose the appropriate database for your company.
4. **Login**: Enter your Odoo credentials (including 2FA if enabled).
5. **Start Managing**: Begin managing your inventory and warehouse operations efficiently.

##  Roadmap

Future improvements planned for Mobo Inventory:
- [ ] **Offline Support**: Enable work without internet with automatic synchronization.
- [ ] **AI Support**: Intelligent stock predictions and optimized replenishment suggestions.

##  Contributing

We welcome contributions to improve Mobo Inventory!
1. Fork the project.
2. Create your feature branch (`git checkout -b feature/NewFeature`).
3. Commit your changes (`git commit -m 'Add NewFeature'`).
4. Push to the branch (`git push origin feature/NewFeature`).
5. Open a Pull Request.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the checks to run first, and
[SECURITY.md](SECURITY.md) for reporting a security problem. Changes are listed in
[CHANGELOG.md](CHANGELOG.md).

##  Maintainers

**Team Mobo at Cybrosys Technologies**
-  [mobo@cybrosys.com](mailto:mobo@cybrosys.com)

## License

This project is primarily licensed under the Apache License 2.0.
It also includes third-party components licensed under:
- MIT License
- GNU Lesser General Public License (LGPL)

See the [LICENSE](LICENSE) file for the main license and [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for details on included dependencies and their respective licenses.

# Changelog

## 1.0.3

### Added
- Odoo 20 support. The app is written for Odoo 16 to 20.
- A board view for products, next to the list.
- The product filters and groups that Odoo itself offers.
- Sign-in on Odoo servers that hide their database list.
- A message for users without rights to a part of the Inventory app.
- A banner while there is no connection.
- A dialog that says when a new version of the app is available.
- Landscape layouts.

### Changed
- Session ids moved to secure storage, and passwords are kept per server,
  database and user.
- A server certificate the device does not trust is refused.
- Amounts are shown in the currency of the company.
- Quantities and prices can be typed with a comma or a dot.
- Dates follow the time zone of the user.
- Odoo's own reason is shown when it refuses a change.
- The name on the sign-in screen is set in Manrope, an open source font.
- Unused code was removed, and classes are described with doc comments.

### Fixed
- Editing a transfer is saved in one step, so it can no longer be saved halfway.
- Editing a product is saved in one step, and archiving only affects that
  variant.
- Stock per location shows the quantity on hand, negative stock included.
- Saved lists of one account or company never show up in another one.
- A list or group that can't be loaded says so and can be retried, instead of
  looking empty.
- A profile photo that could not be uploaded is no longer reported as saved.
- Editing the address no longer clears fields that were not loaded.
- "Synced with server" is only shown when the companies came from the server.
- The app works with a server on the local network without internet.
- An ended session leads back to the sign-in screen.

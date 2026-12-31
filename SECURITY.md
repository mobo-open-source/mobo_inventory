# Security policy

## Reporting a vulnerability

Please do not open a public issue. Email **mobo@cybrosys.com** with a
description, the steps to reproduce it and the app version.

## Supported versions

Security fixes are made for the latest released version.

## Good to know

- Passwords and Odoo session ids are kept in the platform's secure storage
  (Android Keystore, iOS Keychain), and are left out of Android backups.
- A server certificate the device does not trust is refused.
- `http://` servers are allowed. The password is then sent unencrypted, so
  prefer `https://`.

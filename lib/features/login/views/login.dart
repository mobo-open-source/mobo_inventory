import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/login_provider.dart';
import '../pages/server_setup_screen.dart';

/// Entry point of the login feature: the server setup screen under a
/// [LoginProvider].
class LoginPage extends StatelessWidget {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (context) => LoginProvider(),
      child: const ServerSetupScreen(),
    );
  }
}

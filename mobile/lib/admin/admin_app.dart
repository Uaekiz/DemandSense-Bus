import 'package:material_ui/material_ui.dart';

import '../core/theme/app_theme.dart';
import 'admin_session.dart';
import 'screens/admin_dashboard_screen.dart';
import 'screens/admin_login_screen.dart';

class AdminApp extends StatefulWidget {
  final AdminSession session;

  const AdminApp({super.key, required this.session});

  @override
  State<AdminApp> createState() => _AdminAppState();
}

class _AdminAppState extends State<AdminApp> {
  @override
  void dispose() {
    widget.session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'DemandSense Bus | Admin ve Test Paneli',
      theme: AppTheme.lightTheme,
      home: ListenableBuilder(
        listenable: session,
        builder: (context, _) {
          final user = session.user;
          return user == null
              ? AdminLoginScreen(
                  busy: session.busy,
                  message: session.message,
                  onSignIn: session.signIn,
                )
              : AdminDashboardScreen(
                  key: ValueKey(session.revision),
                  user: user,
                  onSignOut: session.signOut,
                  onRun: session.simulate,
                );
        },
      ),
    );
  }
}

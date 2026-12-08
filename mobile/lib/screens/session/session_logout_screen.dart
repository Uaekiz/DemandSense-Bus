import 'package:material_ui/material_ui.dart';

import '../../widgets/error_view.dart';
import '../../widgets/loading_view.dart';

class SessionLogoutScreen extends StatelessWidget {
  final String? errorMessage;
  final VoidCallback? onRetry;

  const SessionLogoutScreen({super.key, this.errorMessage, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final error = errorMessage;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: error == null
                ? const LoadingView(message: 'Güvenli çıkış yapılıyor...')
                : ErrorView(
                    title: 'Güvenli çıkış tamamlanamadı',
                    message: error,
                    onRetry: onRetry,
                  ),
          ),
        ),
      ),
    );
  }
}

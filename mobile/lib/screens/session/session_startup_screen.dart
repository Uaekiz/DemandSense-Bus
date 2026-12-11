import 'package:material_ui/material_ui.dart';

import '../../core/config/app_constants.dart';
import '../../core/theme/app_colors.dart';

import '../../widgets/error_view.dart';
import '../../widgets/loading_view.dart';

class SessionStartupScreen extends StatelessWidget {
  final String? errorMessage;
  final VoidCallback? onRetry;
  final VoidCallback? onReturnToLogin;

  const SessionStartupScreen({
    super.key,
    this.errorMessage,
    this.onRetry,
    this.onReturnToLogin,
  });

  @override
  Widget build(BuildContext context) {
    final error = errorMessage;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.directions_bus_rounded,
                  size: 64,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  AppConstants.appName,
                  style: Theme.of(context).textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                if (error == null)
                  const LoadingView(message: 'Oturumunuz kontrol ediliyor...')
                else ...[
                  Flexible(
                    child: ErrorView(
                      title: 'Oturum doğrulanamadı',
                      message: error,
                      onRetry: onRetry,
                    ),
                  ),
                  if (onReturnToLogin != null)
                    TextButton(
                      key: const Key('session_return_to_login'),
                      onPressed: onReturnToLogin,
                      child: const Text('Giriş ekranına dön'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

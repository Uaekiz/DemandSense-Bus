import 'package:material_ui/material_ui.dart';

class AdminLoginScreen extends StatefulWidget {
  final bool busy;
  final String? message;
  final Future<void> Function(String email, String password) onSignIn;

  const AdminLoginScreen({
    super.key,
    required this.busy,
    required this.message,
    required this.onSignIn,
  });

  @override
  State<AdminLoginScreen> createState() => _AdminLoginScreenState();
}

class _AdminLoginScreenState extends State<AdminLoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscured = true;

  void _submit() {
    if (widget.busy || !_form.currentState!.validate()) return;
    final password = _password.text;
    _password.clear();
    if (!_obscured) setState(() => _obscured = true);
    widget.onSignIn(_email.text.trim(), password);
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = widget.message;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'DemandSense Bus',
                          style: theme.textTheme.headlineLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Admin ve Test Paneli',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 24),
                        TextFormField(
                          controller: _email,
                          enabled: !widget.busy,
                          decoration: const InputDecoration(
                            labelText: 'E-posta',
                          ),
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          validator: (value) {
                            final email = value?.trim() ?? '';
                            return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                    .hasMatch(email)
                                ? null
                                : 'Geçerli bir e-posta adresi girin.';
                          },
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          enabled: !widget.busy,
                          obscureText: _obscured,
                          autocorrect: false,
                          enableSuggestions: false,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _submit(),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Parolanızı girin.'
                              : null,
                          decoration: InputDecoration(
                            labelText: 'Parola',
                            suffixIcon: IconButton(
                              tooltip: _obscured
                                  ? 'Parolayı göster'
                                  : 'Parolayı gizle',
                              onPressed: widget.busy
                                  ? null
                                  : () =>
                                        setState(() => _obscured = !_obscured),
                              icon: Icon(
                                _obscured
                                    ? Icons.visibility
                                    : Icons.visibility_off,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: widget.busy ? null : _submit,
                          child: const Text('Giriş yap'),
                        ),
                        if (widget.busy) ...[
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(
                            semanticsLabel: 'Oturum doğrulanıyor',
                          ),
                        ],
                        if (message != null) ...[
                          const SizedBox(height: 16),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              message,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

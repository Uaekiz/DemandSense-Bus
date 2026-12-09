import 'package:material_ui/material_ui.dart';

import '../../core/config/app_constants.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/observed_future.dart';
import '../../models/bus_line.dart';
import '../../models/user.dart';
import '../../services/transit_service.dart';
import '../../widgets/empty_view.dart';
import '../../widgets/error_view.dart';
import '../../widgets/line_badge.dart';
import '../../widgets/loading_view.dart';
import '../../core/utils/search_normalizer.dart';

class LinesScreen extends StatefulWidget {
  final User user;
  final TransitService transitService;
  final VoidCallback onLogout;
  final void Function(BuildContext context, BusLine line) onLineSelected;
  final bool isMockMode;

  const LinesScreen({
    super.key,
    required this.user,
    required this.transitService,
    required this.onLogout,
    required this.onLineSelected,
    this.isMockMode = false,
  });

  @override
  State<LinesScreen> createState() => _LinesScreenState();
}

class _LinesScreenState extends State<LinesScreen> {
  final _searchController = TextEditingController();

  late Future<List<BusLine>> _linesFuture;

  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _linesFuture = observedFuture(widget.transitService.getLines());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _refreshLines() {
    setState(() {
      _linesFuture = observedFuture(widget.transitService.getLines());
    });
  }

  void _clearSearch() {
    _searchController.clear();

    setState(() {
      _searchQuery = '';
    });
  }

  List<BusLine> _filterLines(List<BusLine> lines) {
    final query = SearchNormalizer.normalize(_searchQuery);

    if (query.isEmpty) {
      return lines;
    }

    return lines.where((line) {
      return SearchNormalizer.matches(
        text: '${line.code} ${line.name}',
        query: query,
      );
    }).toList();
  }

  Widget _buildWelcomeCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Hoş geldiniz,',
            style: TextStyle(color: Color(0xFFD6EDE4), fontSize: 14),
          ),
          const SizedBox(height: 6),
          Text(
            widget.user.displayName,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Bugün nereye gidiyorsunuz?',
            style: TextStyle(color: Colors.white, fontSize: 15),
          ),
          const SizedBox(height: 24),
          const Row(
            children: [
              Icon(Icons.directions_bus_rounded, color: Colors.white, size: 24),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Toplu taşıma talep tahmini',
                  style: TextStyle(color: Color(0xFFD6EDE4), fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      key: const Key('line_search_field'),
      controller: _searchController,
      onChanged: (value) {
        setState(() {
          _searchQuery = value;
        });
      },
      decoration: InputDecoration(
        hintText: 'Hat numarası veya adı ara',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: 'Aramayı temizle',
                onPressed: _clearSearch,
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
  }

  Widget _buildLineCard(BusLine line) {
    return Card(
      child: InkWell(
        key: ValueKey('line_card_${line.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          widget.onLineSelected(context, line);
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LineBadge(code: line.code),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          'Hat detaylarını görüntüle',
                          style: TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              const Row(
                children: [
                  Icon(
                    Icons.location_on_outlined,
                    color: AppColors.primary,
                    size: 18,
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Pilot otobüs hattı',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDemoNotice() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 22),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Demo modu',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 5),
                Text(
                  'Şu anda pilot hat ve örnek '
                  'veriler kullanılmaktadır.',
                  style: TextStyle(
                    color: AppColors.secondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineContent(AsyncSnapshot<List<BusLine>> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: LoadingView(message: 'Hatlar yükleniyor...'),
      );
    }

    if (snapshot.hasError) {
      final error = snapshot.error;

      final message = error is ApiException
          ? error.userMessage
          : 'Hatlar yüklenirken bir sorun oluştu.';

      final isSessionError =
          error is ApiException && error.isAuthenticationError;

      return ErrorView(
        message: message,
        onRetry: isSessionError ? widget.onLogout : _refreshLines,
      );
    }

    final lines = snapshot.data ?? [];

    if (lines.isEmpty) {
      return EmptyView(
        title: 'Hat bulunamadı',
        message: 'Şu anda gösterilecek otobüs hattı yok.',
        icon: Icons.directions_bus_outlined,
        onRetry: _refreshLines,
      );
    }

    final filteredLines = _filterLines(lines);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSearchField(),
        const SizedBox(height: 26),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Otobüs hatları',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                '${filteredLines.length} hat',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (filteredLines.isEmpty)
          EmptyView(
            title: 'Arama sonucu bulunamadı',
            message: 'Farklı bir hat numarası veya adı deneyin.',
            icon: Icons.search_off_rounded,
            onRetry: _clearSearch,
          )
        else
          for (final line in filteredLines) ...[
            _buildLineCard(line),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConstants.appName),
        actions: [
          IconButton(
            tooltip: 'Hatları yenile',
            onPressed: _refreshLines,
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            tooltip: 'Çıkış yap',
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                _buildWelcomeCard(),
                const SizedBox(height: 24),
                FutureBuilder<List<BusLine>>(
                  future: _linesFuture,
                  builder: (context, snapshot) {
                    return _buildLineContent(snapshot);
                  },
                ),
                if (widget.isMockMode) ...[
                  const SizedBox(height: 20),
                  _buildDemoNotice(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

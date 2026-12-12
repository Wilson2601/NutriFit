import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../app_keys.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';

/// Today's meals in one place: the meals still planned and the meals already logged,
/// with the totals eaten so far against the daily targets.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  Map<String, dynamic>? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    if (!auth.isSignedIn) await auth.restoreSession();
    if (!auth.isSignedIn) {
      if (mounted) Navigator.of(context).pushNamedAndRemoveUntil('/role', (route) => false);
      return;
    }
    try {
      final data = await api.progressToday(auth.token!);
      if (mounted) setState(() { _data = data; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _confirmDeleteLog(Map<String, dynamic> m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this log?'),
        content: Text('"${m['recipeName'] ?? 'This meal'}" will no longer count as eaten today.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<ApiService>().deleteMeal(context.read<AuthService>().token!, m['id'] as String);
      await _load();
    } on ApiException catch (e) {
      messengerKey.currentState?.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Widget _tile(Map m, {required bool planned}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        background: planned ? AppColors.blue50 : AppColors.green50,
        onTap: () => Navigator.of(context)
            .pushNamed(planned ? '/planned/${m['id']}' : '/mission')
            .then((_) => _load()),
        child: Row(
          children: [
            Container(
              width: 46, height: 46,
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
              child: Center(child: Text(m['recipeEmoji'] ?? '🍽️', style: const TextStyle(fontSize: 20))),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m['recipeName'] ?? 'Meal', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text('P:${m['protein']}g · C:${m['carbs']}g · F:${m['fat']}g', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                  Text('${m['calories']} kcal', style: const TextStyle(color: AppColors.green700, fontWeight: FontWeight.w800)),
                  Text(planned ? 'Planned · tap to view recipe and cook' : 'Logged · tap to add your meal photo',
                      style: const TextStyle(color: AppColors.muted, fontSize: 11)),
                ],
              ),
            ),
            StatusPill(
              label: planned ? '📅 ${m['mealType'] ?? 'Planned'}' : '✓ ${m['mealType']}',
              background: planned ? AppColors.blue100 : Colors.white,
              textColor: planned ? AppColors.blue700 : AppColors.green700,
            ),
            if (!planned)
              IconButton(
                tooltip: 'Remove this log',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline, color: AppColors.red600, size: 22),
                onPressed: () => _confirmDeleteLog(Map<String, dynamic>.from(m)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List items, {required bool planned, required String empty}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 10),
          child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
        if (items.isEmpty)
          AppCard(background: AppColors.green50, child: Center(child: Text(empty, style: const TextStyle(color: AppColors.muted), textAlign: TextAlign.center)))
        else
          for (final m in items) _tile(m as Map, planned: planned),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final meals = (data?['meals'] as List?) ?? const [];
    final planned = (data?['planned'] as List?) ?? const [];
    return Scaffold(
      backgroundColor: AppColors.paper,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            children: [
              const Text("Today's Meals", style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Planned meals wait for you to cook them. Logged meals count as eaten.', style: TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.red600))
              else if (data == null)
                const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              else ...[
                _section('Planned', planned, planned: true, empty: 'No planned meals. Open Optimize Recipe on Home and tap "Plan to eat".'),
                _section('Logged', meals, planned: false, empty: 'Nothing logged yet today.'),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pushNamed('/scale').then((_) => _load()),
                  child: const Text('🔬 Optimize a recipe for the next meal'),
                ),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: const BottomNav(currentIndex: 1),
    );
  }
}

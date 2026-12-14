import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets/sticky_action_bar.dart';

/// Daily macro targets for the signed-in client. A client without a coach can set them here;
/// when a coach is linked, the coach's targets are shown and cannot be changed.
class MyTargetsScreen extends StatefulWidget {
  const MyTargetsScreen({super.key});
  @override
  State<MyTargetsScreen> createState() => _MyTargetsScreenState();
}

class _MyTargetsScreenState extends State<MyTargetsScreen> {
  final _protein = TextEditingController();
  final _carbs = TextEditingController();
  final _fat = TextEditingController();
  final _calories = TextEditingController();
  bool _loaded = false;
  bool _editable = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _fill(Map<String, dynamic> t) {
    _protein.text = '${(t['proteinG'] as num).round()}';
    _carbs.text = '${(t['carbsG'] as num).round()}';
    _fat.text = '${(t['fatG'] as num).round()}';
    _calories.text = '${(t['calories'] as num).round()}';
  }

  Future<void> _load() async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    try {
      final res = await api.myTarget(auth.token!);
      if (!mounted) return;
      setState(() {
        _editable = res['editable'] == true;
        _fill(res['target'] as Map<String, dynamic>);
        _loaded = true;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() { _error = e.message; _loaded = true; });
    }
  }

  Future<void> _useSuggested() async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    try {
      final res = await api.suggestedTarget(auth.token!);
      if (mounted) setState(() { _fill(res['target'] as Map<String, dynamic>); _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save() async {
    setState(() { _saving = true; _error = null; });
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    try {
      await api.setMyTarget(auth.token!, {
        'proteinG': double.tryParse(_protein.text) ?? 0,
        'carbsG': double.tryParse(_carbs.text) ?? 0,
        'fatG': double.tryParse(_fat.text) ?? 0,
        'calories': double.tryParse(_calories.text) ?? 0,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Targets saved')));
      Navigator.of(context).pushNamedAndRemoveUntil('/home', (r) => false);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        backgroundColor: Colors.white, foregroundColor: AppColors.ink, elevation: 0,
        title: const Text('My Targets', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
      ),
      bottomNavigationBar: (_loaded && _editable)
          ? StickyActionBar(safeBottom: true, children: [
              OutlinedButton(onPressed: _saving ? null : _useSuggested, child: const Text('✨ Use suggested values')),
              const SizedBox(height: 8),
              ElevatedButton(onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : '💾 Save targets')),
            ])
          : null,
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                AppCard(
                  background: _editable ? AppColors.green100 : AppColors.blue50,
                  child: Text(
                    _editable
                        ? 'You do not have a coach, so you can set your own daily targets. "Use suggested values" gives a rough estimate from your weight and goal. It is not medical advice.'
                        : 'Your coach sets your daily targets, so they cannot be changed here. Ask your coach if you want them updated.',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: const TextStyle(color: AppColors.red600))),
                const SizedBox(height: 18),
                _field('⚡', 'Total Calories', _calories, 'kcal', AppColors.purple100, AppColors.purple600),
                const SizedBox(height: 12),
                _field('🥩', 'Protein', _protein, 'g', AppColors.green100, AppColors.green700),
                const SizedBox(height: 12),
                _field('🌾', 'Carbohydrates', _carbs, 'g', AppColors.orange100, AppColors.orange600),
                const SizedBox(height: 12),
                _field('🥑', 'Dietary Fat', _fat, 'g', AppColors.blue100, AppColors.blue700),
              ],
            ),
    );
  }

  Widget _field(String icon, String label, TextEditingController c, String unit, Color bg, Color color) {
    return AppCard(
      background: bg,
      child: Row(children: [
        Text(icon, style: const TextStyle(fontSize: 22)),
        const SizedBox(width: 12),
        Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800))),
        SizedBox(
          width: 80,
          child: TextField(
            controller: c,
            enabled: _editable,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: color),
            decoration: const InputDecoration(border: InputBorder.none, filled: false, contentPadding: EdgeInsets.zero, isDense: true),
          ),
        ),
        const SizedBox(width: 4),
        Text(unit, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

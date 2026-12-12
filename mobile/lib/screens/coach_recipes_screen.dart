import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets/coach_nav.dart';
import '../widgets/recipe_image.dart';

const _tags = ['All', 'Protein', 'Low Carb', 'Quick Prep', 'Balanced'];

/// Coach page: browse the recipes, open one to read its ingredients, and share it with a client in one tap.
class CoachRecipesScreen extends StatefulWidget {
  const CoachRecipesScreen({super.key});

  @override
  State<CoachRecipesScreen> createState() => _CoachRecipesScreenState();
}

class _CoachRecipesScreenState extends State<CoachRecipesScreen> {
  List<dynamic> _recipes = [];
  String _tag = 'All';
  String _search = '';
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    try {
      final data = await api.recipes(auth.token!, tag: _tag, search: _search);
      if (mounted) setState(() { _recipes = data['recipes']; _error = null; });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Asks which client to send the recipe to, then sends it as a recipe card in the chat.
  Future<void> _share(Map recipe) async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    final messenger = ScaffoldMessenger.of(context);
    List clients;
    try {
      clients = (await api.coachClients(auth.token!))['clients'] as List;
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    if (clients.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('You have no clients yet. Add a client first.')));
      return;
    }
    final client = await showModalBottomSheet<Map>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('Share "${recipe['name']}" with', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
          for (final c in clients)
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(c['name'] as String),
              onTap: () => Navigator.of(ctx).pop(c as Map),
            ),
        ]),
      ),
    );
    if (client == null) return;
    try {
      await api.sendChatMessage(auth.token!, client['id'] as String, '', recipeId: recipe['id'] as String);
      messenger.showSnackBar(SnackBar(content: Text('Shared with ${client['name']}')));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _open(Map r) {
    final ingredients = (r['ingredients'] as List?) ?? const [];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.75,
          maxChildSize: 0.95,
          builder: (_, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.all(20),
            children: [
              Row(children: [
                RecipeImage(imageUrl: r['imageUrl'] as String?, emoji: (r['emoji'] ?? '🍽') as String, size: 64, radius: 16, background: AppColors.green100),
                const SizedBox(width: 14),
                Expanded(child: Text(r['name'] as String, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
              ]),
              const SizedBox(height: 12),
              Text('${r['baseCalories']} kcal · P ${r['baseProtein']}g · C ${r['baseCarbs']}g · F ${r['baseFat']}g',
                  style: const TextStyle(color: AppColors.green700, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              const Text('Ingredients', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              for (final i in ingredients)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text('${i['emoji'] ?? ''} ${i['name']} · ${i['baseAmount']} ${i['unit'] ?? 'g'}'),
                ),
              if ((r['steps'] as List?)?.isNotEmpty ?? false) ...[
                const SizedBox(height: 16),
                const Text('Steps', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                for (final (n, st) in (r['steps'] as List).indexed)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('${n + 1}. $st')),
              ],
              const SizedBox(height: 20),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.blue600),
                onPressed: () { Navigator.of(ctx).pop(); _share(r); },
                child: const Text('📤 Share with a client'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.paper,
      bottomNavigationBar: const CoachNav(currentIndex: 2),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Recipes', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              const Text('Open a recipe, or tap the share icon to send it to a client.', style: TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              TextField(
                decoration: const InputDecoration(hintText: 'Search recipes', prefixIcon: Icon(Icons.search)),
                onChanged: (v) { _search = v; _load(); },
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final t in _tags)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(t), selected: _tag == t, onSelected: (_) { setState(() => _tag = t); _load(); }),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                        ? Text(_error!, style: const TextStyle(color: AppColors.red600))
                        : _recipes.isEmpty
                            ? const Center(child: Text('No recipes found.', style: TextStyle(color: AppColors.muted)))
                            : ListView.builder(
                                itemCount: _recipes.length,
                                itemBuilder: (_, i) {
                                  final r = _recipes[i] as Map;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: AppCard(
                                      background: Colors.white,
                                      onTap: () => _open(r),
                                      child: Row(children: [
                                        RecipeImage(imageUrl: r['imageUrl'] as String?, emoji: (r['emoji'] ?? '🍽') as String, size: 54, radius: 14, background: AppColors.green100),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                            Text(r['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                                            Text('${r['baseCalories']} kcal · ${r['tag'] ?? ''}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                                          ]),
                                        ),
                                        IconButton(
                                          tooltip: 'Share with a client',
                                          icon: const Icon(Icons.share_outlined, color: AppColors.blue600),
                                          onPressed: () => _share(r),
                                        ),
                                      ]),
                                    ),
                                  );
                                },
                              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

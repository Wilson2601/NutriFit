import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/in_app_notifier.dart';
import '../widgets/user_avatar.dart';
import 'package:provider/provider.dart';

import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../theme.dart';
import '../widgets/bottom_nav.dart';

/// One chat thread between a coach and a client.
/// - A client opens it without arguments (their own thread).
/// - A coach opens it with the client's id.
class ChatScreen extends StatefulWidget {
  final String? clientId;
  const ChatScreen({super.key, this.clientId});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  String _title = 'Chat';
  String? _error;
  bool _loading = true;
  bool _sending = false;
  bool _noCoach = false;
  Timer? _poll;

  late final String _clientId;
  late final String _myUid;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthService>();
    _myUid = (auth.user?['uid'] ?? '') as String;
    _clientId = widget.clientId ?? _myUid;
    _title = auth.role == 'coach' ? 'Client' : 'My Coach';
    _notifier.activeChatClientId = _clientId;
    _notifier.markChatRead(_clientId);
    _load(initial: true);
    // Simple polling keeps the thread fresh while the screen is open.
    // Push notifications cover the case when the app is in the background.
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _load());
  }

  @override
  void dispose() {
    _notifier.activeChatClientId = null;
    _poll?.cancel();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  final Map<String, Uint8List> _images = {};
  final Set<String> _loadingImages = {};
  Map<String, dynamic>? _peer;
  late final InAppNotifier _notifier = context.read<InAppNotifier>();

  Future<void> _load({bool initial = false}) async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    if (auth.token == null) return;
    try {
      if (initial && auth.role != 'coach') {
        final res = await api.myCoach(auth.token!);
        if (res['coach'] == null) {
          _poll?.cancel();
          if (mounted) setState(() { _noCoach = true; _loading = false; });
          return;
        }
      }
      final data = await api.chatThread(auth.token!, _clientId);
      final list = (data['messages'] as List).cast<Map<String, dynamic>>();
      if (!mounted) return;
      final changed = list.length != _messages.length;
      setState(() {
        _messages = list;
        _loading = false;
        _error = null;
        if (auth.role == 'coach') {
          _title = data['client']['name'] as String;
          _peer = Map<String, dynamic>.from(data['client'] as Map);
        }
      });
      _fetchImages();
      if (changed) {
        _scrollToEnd();
        // Fire and forget: mark incoming messages as read.
        api.markChatRead(auth.token!, _clientId).catchError((_) {});
      }
    } catch (e) {
      if (!mounted) return;
      // Keep showing old messages on a transient polling error; only surface the first failure.
      if (initial) setState(() { _error = e.toString(); _loading = false; });
    }
  }


  /// Photos are not part of the polled thread (to keep it light): fetch each one once and keep it.
  Future<void> _fetchImages() async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    for (final m in _messages) {
      final id = m['id'] as String?;
      if (id == null || m['hasImage'] != true || _images.containsKey(id) || _loadingImages.contains(id)) continue;
      _loadingImages.add(id);
      try {
        final b64 = await api.chatMessageImage(auth.token!, _clientId, id);
        if (mounted) setState(() => _images[id] = base64Decode(b64));
      } catch (_) {
        // Try again at the next poll.
      } finally {
        _loadingImages.remove(id);
      }
    }
  }

  Future<void> _sendPhoto(ImageSource source) async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    try {
      final picked = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 85);
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      setState(() => _sending = true);
      final res = await api.sendChatMessage(auth.token!, _clientId, '', imageBase64: base64Encode(bytes));
      final msg = res['message'] as Map<String, dynamic>;
      _images[msg['id'] as String] = bytes;
      setState(() => _messages = [..._messages, msg]);
      _scrollToEnd();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _attachMenu() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () { Navigator.of(ctx).pop(); _sendPhoto(ImageSource.camera); },
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () { Navigator.of(ctx).pop(); _sendPhoto(ImageSource.gallery); },
          ),
        ]),
      ),
    );
  }

  /// Coach only: pick one of the recipes and send it to the client as a card.
  Future<void> _shareRecipe() async {
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    List recipes;
    try {
      recipes = (await api.recipes(auth.token!))['recipes'] as List;
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      return;
    }
    if (!mounted) return;
    final picked = await showModalBottomSheet<Map>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.6,
          child: Column(children: [
            const Padding(padding: EdgeInsets.all(16), child: Text('Recommend a recipe', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
            Expanded(
              child: ListView(children: [
                for (final r in recipes)
                  ListTile(
                    leading: Text((r['emoji'] ?? '🍽') as String, style: const TextStyle(fontSize: 26)),
                    title: Text(r['name'] as String),
                    subtitle: Text('${r['baseCalories'] ?? ''} kcal · ${r['tag'] ?? ''}'),
                    onTap: () => Navigator.of(ctx).pop(r as Map),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final res = await api.sendChatMessage(auth.token!, _clientId, _controller.text.trim(), recipeId: picked['id'] as String);
      _controller.clear();
      setState(() => _messages = [..._messages, res['message'] as Map<String, dynamic>]);
      _scrollToEnd();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _recipeCard(Map recipe, bool mine, bool isCoach) {
    return InkWell(
      onTap: isCoach ? null : () => Navigator.of(context).pushNamed('/scale/${recipe['id']}'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFDFE6DB))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text((recipe['emoji'] ?? '🍽') as String, style: const TextStyle(fontSize: 28)),
          const SizedBox(width: 10),
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Recommended recipe', style: TextStyle(fontSize: 10, color: AppColors.muted, fontWeight: FontWeight.w700)),
              Text(recipe['name'] as String, style: const TextStyle(color: AppColors.ink, fontWeight: FontWeight.w800)),
              Text('${recipe['calories'] ?? ''} kcal', style: const TextStyle(color: AppColors.green700, fontSize: 12, fontWeight: FontWeight.w700)),
              if (!isCoach) const Text('Tap to open and optimise', style: TextStyle(color: AppColors.muted, fontSize: 11)),
            ]),
          ),
        ]),
      ),
    );
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    final auth = context.read<AuthService>();
    final api = context.read<ApiService>();
    setState(() => _sending = true);
    try {
      final res = await api.sendChatMessage(auth.token!, _clientId, text);
      _controller.clear();
      setState(() => _messages = [..._messages, res['message'] as Map<String, dynamic>]);
      _scrollToEnd();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _time(String iso) {
    final t = DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m ${t.hour >= 12 ? 'PM' : 'AM'}';
  }

  @override
  Widget build(BuildContext context) {
    final isCoach = context.read<AuthService>().role == 'coach';
    final accent = isCoach ? AppColors.blue600 : AppColors.green600;

    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.ink,
        elevation: 0,
        title: Row(children: [
          if (_peer != null) ...[PersonAvatar(data: _peer, size: 34, fontSize: 12, color: AppColors.blue600), const SizedBox(width: 10)],
          Flexible(child: Text(_title, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
        ]),
      ),
      bottomNavigationBar: isCoach ? null : const BottomNav(currentIndex: 3),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _noCoach
                    ? const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Text(
                            'You do not have a coach yet, so there is nobody to message. You can still set your own daily targets in Profile > My Targets. Ask a coach to add you using your registered email address.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: AppColors.muted),
                          ),
                        ),
                      )
                : _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: AppColors.red600))))
                    : _messages.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Text(
                                isCoach ? 'No messages yet. Say hello to your client.' : 'No messages yet. Ask your coach anything about your plan.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: AppColors.muted),
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.all(16),
                            itemCount: _messages.length,
                            itemBuilder: (_, i) {
                              final m = _messages[i];
                              final mine = m['senderId'] == _myUid;
                              return Align(
                                alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                                  decoration: BoxDecoration(
                                    color: mine ? accent : Colors.white,
                                    borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(16),
                                      topRight: const Radius.circular(16),
                                      bottomLeft: Radius.circular(mine ? 16 : 4),
                                      bottomRight: Radius.circular(mine ? 4 : 16),
                                    ),
                                    border: mine ? null : Border.all(color: const Color(0xFFDFE6DB)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (m['recipe'] is Map) _recipeCard(m['recipe'] as Map, mine, isCoach),
                                      if (m['hasImage'] == true)
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 6),
                                          child: _images[m['id']] != null
                                              ? ClipRRect(
                                                  borderRadius: BorderRadius.circular(10),
                                                  child: GestureDetector(
                                                    onTap: () => showDialog<void>(
                                                      context: context,
                                                      builder: (_) => Dialog(child: InteractiveViewer(child: Image.memory(_images[m['id']]!))),
                                                    ),
                                                    child: Image.memory(_images[m['id']]!, width: 200, fit: BoxFit.cover),
                                                  ),
                                                )
                                              : const SizedBox(width: 200, height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
                                        ),
                                      if ((m['text'] as String? ?? '').isNotEmpty)
                                        Text(m['text'] as String, style: TextStyle(color: mine ? Colors.white : AppColors.ink, fontSize: 14.5)),
                                      const SizedBox(height: 3),
                                      Text(_time(m['createdAt'] as String),
                                          style: TextStyle(fontSize: 10, color: mine ? Colors.white70 : AppColors.muted)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
          if (!_noCoach) SafeArea(
            top: false,
            child: Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(children: [
                IconButton(
                  tooltip: 'Send a photo',
                  onPressed: _sending ? null : _attachMenu,
                  icon: Icon(Icons.add_photo_alternate_outlined, color: accent),
                ),
                if (isCoach)
                  IconButton(
                    tooltip: 'Recommend a recipe',
                    onPressed: _sending ? null : _shareRecipe,
                    icon: Icon(Icons.restaurant_menu, color: accent),
                  ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 1000,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    decoration: InputDecoration(
                      hintText: 'Type a message…',
                      counterText: '',
                      filled: true,
                      fillColor: AppColors.paper,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  style: IconButton.styleFrom(backgroundColor: accent),
                  onPressed: _sending ? null : _send,
                  icon: const Icon(Icons.send_rounded, size: 20),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

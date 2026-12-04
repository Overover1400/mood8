import 'package:flutter/material.dart';

import '../../services/challenge_service.dart';

/// Settings → Blocked users: the list, with a way to undo each block.
class BlockedUsersScreen extends StatefulWidget {
  const BlockedUsersScreen({super.key});

  @override
  State<BlockedUsersScreen> createState() => _BlockedUsersScreenState();
}

class _BlockedUsersScreenState extends State<BlockedUsersScreen> {
  List<({int id, String name})>? _users;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final users = await ChallengeService().blockedUsers();
      if (!mounted) return;
      setState(() {
        _users = users;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error =
          e is ChallengeError ? e.message : 'Could not load the list.');
    }
  }

  Future<void> _unblock(int id) async {
    try {
      await ChallengeService().unblock(id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(e is ChallengeError ? e.message : 'Could not unblock.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final users = _users;
    return Scaffold(
      appBar: AppBar(title: const Text('Blocked users')),
      body: _error != null
          ? Center(child: Text(_error!))
          : users == null
              ? const Center(child: CircularProgressIndicator())
              : users.isEmpty
                  ? const Center(child: Text("You haven't blocked anyone."))
                  : ListView(
                      children: [
                        for (final u in users)
                          ListTile(
                            title: Text(u.name),
                            trailing: TextButton(
                              onPressed: () => _unblock(u.id),
                              child: const Text('Unblock'),
                            ),
                          ),
                      ],
                    ),
    );
  }
}

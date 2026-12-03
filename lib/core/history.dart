// Rolling status history for the graphs (battery, CPU, memory).
class HistoryStore {
  /// peer id (or 'me') -> samples of {ts, bat, cpu, ram}.
  final map = <String, List<Map<String, dynamic>>>{};
  static const cap = 240; // 40 minutes at one sample per 10 s

  void add(String id, Map<String, dynamic> s) {
    final l = map.putIfAbsent(id, () => []);
    l.add({
      'ts': DateTime.now().millisecondsSinceEpoch,
      if (s['battery'] != null) 'bat': s['battery'],
      if (s['cpu'] != null) 'cpu': s['cpu'],
      if (s['ram'] != null) 'ram': s['ram'],
    });
    if (l.length > cap) l.removeRange(0, l.length - cap);
  }
}

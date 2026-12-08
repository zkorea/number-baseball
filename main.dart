import 'dart:async';
import 'dart:ffi';
import 'dart:io' show Platform;
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const NumberBaseballApp());
}

class NumberBaseballApp extends StatelessWidget {
  const NumberBaseballApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '숫자 야구 720',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const BaseballHomePage(),
    );
  }
}

enum GameMode { humanGuess, computerGuess }

class GuessRecord {
  final String guess;
  final int strike;
  final int ball;
  final int? remainingCount;

  GuessRecord({
    required this.guess,
    required this.strike,
    required this.ball,
    this.remainingCount,
  });
}

class SoundHelper {
  static final AudioPlayer _player = AudioPlayer();

  static Future<void> playResultSound(int strike, int ball) async {
    if (!kIsWeb && Platform.isAndroid) {
      if (strike == 3) {
        HapticFeedback.heavyImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    }

    try {
      if (strike == 3) {
        await _playTone(523.25, 110); // 도
        await _playTone(659.25, 110); // 미
        await _playTone(783.99, 240); // 솔
      } else if (strike > 0) {
        await _playTone(660.0, 140);
      } else if (ball > 0) {
        await _playTone(440.0, 140);
      } else {
        await _playTone(220.0, 180);
      }
    } catch (_) {
      _windowsBeepFallback(strike, ball);
    }
  }

  static Future<void> _playTone(double freq, int durationMs) async {
    final bytes = _generateWav(freq, durationMs);
    await _player.stop();
    await _player.play(BytesSource(bytes));
    await Future.delayed(Duration(milliseconds: durationMs + 20));
  }

  static Uint8List _generateWav(double freq, int durationMs) {
    const sampleRate = 22050;
    final numSamples = (sampleRate * durationMs / 1000).round();
    final dataSize = numSamples * 2;
    final buffer = ByteData(44 + dataSize);

    void writeStr(int offset, String s) {
      for (int i = 0; i < s.length; i++) {
        buffer.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeStr(0, 'RIFF');
    buffer.setUint32(4, 36 + dataSize, Endian.little);
    writeStr(8, 'WAVE');
    writeStr(12, 'fmt ');
    buffer.setUint32(16, 16, Endian.little);
    buffer.setUint16(20, 1, Endian.little);
    buffer.setUint16(22, 1, Endian.little);
    buffer.setUint32(24, sampleRate, Endian.little);
    buffer.setUint32(28, sampleRate * 2, Endian.little);
    buffer.setUint16(32, 2, Endian.little);
    buffer.setUint16(34, 16, Endian.little);
    writeStr(36, 'data');
    buffer.setUint32(40, dataSize, Endian.little);

    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      final envelope = i < 200
          ? i / 200.0
          : (i > numSamples - 200 ? (numSamples - i) / 200.0 : 1.0);
      final sample = (sin(2 * pi * freq * t) * 0.35 * envelope * 32767).round();
      buffer.setInt16(44 + i * 2, sample, Endian.little);
    }
    return buffer.buffer.asUint8List();
  }

  static void _windowsBeepFallback(int strike, int ball) {
    if (kIsWeb || !Platform.isWindows) return;
    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final beep = kernel32.lookupFunction<
          Int32 Function(Uint32 dwFreq, Uint32 dwDuration),
          int Function(int dwFreq, int dwDuration)>('Beep');
      if (strike == 3) {
        beep(523, 120);
        beep(659, 120);
        beep(784, 240);
      } else if (strike > 0) {
        beep(660, 140);
      } else if (ball > 0) {
        beep(440, 140);
      } else {
        beep(220, 180);
      }
    } catch (_) {}
  }
}

class BaseballHomePage extends StatefulWidget {
  const BaseballHomePage({super.key});

  @override
  State<BaseballHomePage> createState() => _BaseballHomePageState();
}

class _BaseballHomePageState extends State<BaseballHomePage> {
  final Random _random = Random();
  final TextEditingController _inputController = TextEditingController();
  late final List<String> _allPermutations;

  GameMode _mode = GameMode.humanGuess;
  bool _soundEnabled = true;

  // 내가 맞추기 상태
  String _secretAnswer = '';
  List<String> _humanCandidates = [];
  final List<GuessRecord> _humanHistory = [];
  bool _humanWon = false;
  bool _humanRevealed = false;
  final Set<int> _revealedHintIndices = {};
  String _humanStatusMessage = '0~9 중 서로 다른 숫자 3자리를 입력하세요. (012 가능)';

  // 컴퓨터가 맞추기 상태
  List<String> _pcCandidates = [];
  final List<GuessRecord> _pcHistory = [];
  String _currentPcGuess = '';
  int _selectedStrike = 0;
  int _selectedBall = 0;
  bool _pcWon = false;
  bool _pcConflict = false;
  String _pcStatusMessage = '';

  @override
  void initState() {
    super.initState();
    _allPermutations = _generateAll720();
    _resetHumanGame();
    _resetPcGame();
  }

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  List<String> _generateAll720() {
    final list = <String>[];
    for (int i = 0; i <= 9; i++) {
      for (int j = 0; j <= 9; j++) {
        if (i == j) continue;
        for (int k = 0; k <= 9; k++) {
          if (k == i || k == j) continue;
          list.add('$i$j$k');
        }
      }
    }
    return list;
  }

  (int, int) _judge(String guess, String answer) {
    int s = 0;
    int b = 0;
    for (int i = 0; i < 3; i++) {
      if (guess[i] == answer[i]) {
        s++;
      } else if (answer.contains(guess[i])) {
        b++;
      }
    }
    return (s, b);
  }

  void _resetHumanGame() {
    setState(() {
      _secretAnswer = _allPermutations[_random.nextInt(_allPermutations.length)];
      _humanCandidates = List<String>.from(_allPermutations);
      _humanHistory.clear();
      _humanWon = false;
      _humanRevealed = false;
      _revealedHintIndices.clear();
      _inputController.clear();
      _humanStatusMessage = '새 게임 시작! 0~9 중 서로 다른 3자리를 입력하세요.';
    });
  }

  void _submitHumanGuess() {
    if (_humanWon || _humanRevealed) return;
    final guess = _inputController.text.trim();
    if (guess.length != 3 ||
        !RegExp(r'^\d{3}$').hasMatch(guess) ||
        guess.split('').toSet().length != 3) {
      setState(() {
        _humanStatusMessage = '⚠ 0~9 중 서로 다른 숫자 3자리를 입력해야 합니다.';
      });
      return;
    }

    final (s, b) = _judge(guess, _secretAnswer);
    _humanCandidates = _humanCandidates.where((c) => _judge(guess, c) == (s, b)).toList();

    if (_soundEnabled) {
      SoundHelper.playResultSound(s, b);
    }

    setState(() {
      _humanHistory.insert(
        0,
        GuessRecord(
          guess: guess,
          strike: s,
          ball: b,
          remainingCount: _humanCandidates.length,
        ),
      );
      _inputController.clear();
      if (s == 3) {
        _humanWon = true;
        _humanStatusMessage = '★ 홈런! ${_humanHistory.length}번 만에 정답($_secretAnswer)을 맞췄습니다!';
      } else if (s == 0 && b == 0) {
        _humanStatusMessage = 'OUT! (남은 가능 후보: ${_humanCandidates.length}개)';
      } else {
        _humanStatusMessage = '${s}S ${b}B (남은 가능 후보: ${_humanCandidates.length}개)';
      }
    });
  }

  void _giveHint() {
    if (_humanWon || _humanRevealed) return;
    final available = [0, 1, 2].where((i) => !_revealedHintIndices.contains(i)).toList();
    if (available.isEmpty) {
      setState(() {
        _humanStatusMessage = '💡 3자리 힌트가 모두 공개되었습니다: ${_formatHints()}';
      });
      return;
    }
    final picked = available[_random.nextInt(available.length)];
    setState(() {
      _revealedHintIndices.add(picked);
      _humanStatusMessage = '💡 힌트: ${picked + 1}번째 숫자는 [${_secretAnswer[picked]}] 입니다. (${_formatHints()})';
    });
  }

  String _formatHints() {
    return [0, 1, 2]
        .map((i) => _revealedHintIndices.contains(i) ? _secretAnswer[i] : '*')
        .join('');
  }

  void _pickRandomCandidate() {
    if (_humanWon || _humanRevealed || _humanCandidates.isEmpty) return;
    final picked = _humanCandidates[_random.nextInt(_humanCandidates.length)];
    setState(() {
      _inputController.text = picked;
      _humanStatusMessage = '🎲 남은 후보 ${_humanCandidates.length}개 중 [$picked]를 입력창에 채웠습니다.';
    });
  }

  void _showRemainingCandidatesDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('남은 가능 후보 (${_humanCandidates.length}개)'),
        content: SizedBox(
          width: 360,
          height: 320,
          child: _humanCandidates.isEmpty
              ? const Center(child: Text('남은 후보가 없습니다.'))
              : SingleChildScrollView(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: _humanCandidates
                        .map(
                          (c) => ActionChip(
                            label: Text(
                              c,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            onPressed: (_humanWon || _humanRevealed)
                                ? null
                                : () {
                                    setState(() {
                                      _inputController.text = c;
                                    });
                                    Navigator.pop(context);
                                  },
                          ),
                        )
                        .toList(),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  void _revealAnswer() {
    if (_humanWon || _humanRevealed) return;
    setState(() {
      _humanRevealed = true;
      _humanStatusMessage = '🏳 정답 공개: [$_secretAnswer] 입니다. 새 게임을 시작하세요.';
    });
  }

  void _resetPcGame() {
    setState(() {
      _pcCandidates = List<String>.from(_allPermutations);
      _pcHistory.clear();
      _pcWon = false;
      _pcConflict = false;
      _selectedStrike = 0;
      _selectedBall = 0;
      _currentPcGuess = '012';
      _pcStatusMessage = '마음속으로 3자리 숫자를 정한 뒤, 아래 숫자의 S/B 결과를 입력하세요.';
    });
  }

  String _pickBestPcGuess(List<String> candidates) {
    if (candidates.length <= 2) return candidates.first;

    String bestGuess = candidates.first;
    int minMaxBucket = 999999;

    // 후보가 많을 때는 후보군 내에서, 적을 때는 전체 720개에서 최적의 소거 숫자 탐색
    final searchPool = candidates.length > 150 ? candidates : _allPermutations;

    for (final g in searchPool) {
      final buckets = <int, int>{};
      int maxBucket = 0;
      for (final c in candidates) {
        final (s, b) = _judge(g, c);
        final key = s * 10 + b;
        final count = (buckets[key] ?? 0) + 1;
        buckets[key] = count;
        if (count > maxBucket) {
          maxBucket = count;
          if (maxBucket >= minMaxBucket) break;
        }
      }
      if (maxBucket < minMaxBucket ||
          (maxBucket == minMaxBucket && candidates.contains(g) && !candidates.contains(bestGuess))) {
        minMaxBucket = maxBucket;
        bestGuess = g;
      }
    }
    return bestGuess;
  }

  void _submitPcResult() {
    if (_pcWon || _pcConflict) return;
    if (_selectedStrike + _selectedBall > 3) {
      setState(() {
        _pcStatusMessage = '⚠ 스트라이크 + 볼의 합은 3을 넘을 수 없습니다.';
      });
      return;
    }

    if (_soundEnabled) {
      SoundHelper.playResultSound(_selectedStrike, _selectedBall);
    }

    if (_selectedStrike == 3) {
      setState(() {
        _pcHistory.insert(
          0,
          GuessRecord(guess: _currentPcGuess, strike: 3, ball: 0, remainingCount: 1),
        );
        _pcWon = true;
        _pcStatusMessage = '★ 컴퓨터가 ${_pcHistory.length}번 만에 정답($_currentPcGuess)을 맞췄습니다!';
      });
      return;
    }

    final nextCandidates = _pcCandidates
        .where((c) => _judge(_currentPcGuess, c) == (_selectedStrike, _selectedBall))
        .toList();

    setState(() {
      _pcHistory.insert(
        0,
        GuessRecord(
          guess: _currentPcGuess,
          strike: _selectedStrike,
          ball: _selectedBall,
          remainingCount: nextCandidates.length,
        ),
      );
      _pcCandidates = nextCandidates;

      if (_pcCandidates.isEmpty) {
        _pcConflict = true;
        _pcStatusMessage = '⚠ 입력하신 S/B 결과에 모순이 있어 가능한 숫자가 0개입니다.';
      } else {
        _currentPcGuess = _pickBestPcGuess(_pcCandidates);
        _selectedStrike = 0;
        _selectedBall = 0;
        _pcStatusMessage = '남은 후보: ${_pcCandidates.length}개 | 최적의 다음 숫자를 제시했습니다.';
      }
    });
  }

  Widget _buildRecordTile(GuessRecord rec, int turnNumber) {
    Color bgColor;
    Color borderColor;
    String badgeText;
    IconData iconData;

    if (rec.strike == 3) {
      bgColor = Colors.amber.shade100;
      borderColor = Colors.black;
      badgeText = '[★홈런] 3S';
      iconData = Icons.emoji_events;
    } else if (rec.strike == 0 && rec.ball == 0) {
      bgColor = Colors.grey.shade300;
      borderColor = Colors.black54;
      badgeText = '[OUT]';
      iconData = Icons.block;
    } else {
      bgColor = rec.strike > 0 ? Colors.blue.shade50 : Colors.green.shade50;
      borderColor = Colors.black87;
      badgeText = '${rec.strike}S ${rec.ball}B';
      iconData = Icons.sports_baseball;
    }

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor, width: 1.5),
      ),
      child: Row(
        children: [
          Text('#$turnNumber', style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          Text(
            rec.guess,
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              letterSpacing: 3,
            ),
          ),
          const Spacer(),
          if (rec.remainingCount != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '(${rec.remainingCount})',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          Icon(iconData, size: 18, color: Colors.black87),
          const SizedBox(width: 6),
          Text(
            badgeText,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('숫자 야구 (720)'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: _soundEnabled ? '소리 끄기' : '소리 켜기',
            icon: Icon(_soundEnabled ? Icons.volume_up : Icons.volume_off),
            onPressed: () => setState(() => _soundEnabled = !_soundEnabled),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                SegmentedButton<GameMode>(
                  segments: const [
                    ButtonSegment(
                      value: GameMode.humanGuess,
                      label: Text('내가 맞추기'),
                      icon: Icon(Icons.person),
                    ),
                    ButtonSegment(
                      value: GameMode.computerGuess,
                      label: Text('컴퓨터가 맞추기'),
                      icon: Icon(Icons.computer),
                    ),
                  ],
                  selected: {_mode},
                  onSelectionChanged: (val) => setState(() => _mode = val.first),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _mode == GameMode.humanGuess
                      ? _buildHumanMode()
                      : _buildPcMode(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHumanMode() {
    final isFinished = _humanWon || _humanRevealed;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.indigo.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.indigo.shade200),
          ),
          child: Text(
            _humanStatusMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                enabled: !isFinished,
                maxLength: 3,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                  labelText: '3자리 숫자 입력 (예: 012)',
                  counterText: '',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _submitHumanGuess(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: isFinished ? null : _submitHumanGuess,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              ),
              child: const Text('확인'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: isFinished ? null : _giveHint,
              icon: const Icon(Icons.lightbulb_outline, size: 16),
              label: const Text('힌트'),
            ),
            OutlinedButton.icon(
              onPressed: isFinished ? null : _pickRandomCandidate,
              icon: const Icon(Icons.casino_outlined, size: 16),
              label: const Text('아무거나'),
            ),
            OutlinedButton.icon(
              onPressed: _showRemainingCandidatesDialog,
              icon: const Icon(Icons.list_alt, size: 16),
              label: Text('남은 후보 (${_humanCandidates.length})'),
            ),
            OutlinedButton.icon(
              onPressed: isFinished ? null : _revealAnswer,
              icon: const Icon(Icons.flag_outlined, size: 16),
              label: const Text('답 보기'),
            ),
            FilledButton.tonalIcon(
              onPressed: _resetHumanGame,
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('새 게임'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: _humanHistory.length,
            itemBuilder: (context, idx) =>
                _buildRecordTile(_humanHistory[idx], _humanHistory.length - idx),
          ),
        ),
      ],
    );
  }

  Widget _buildPcMode() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.teal.shade50,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.teal.shade200),
          ),
          child: Text(
            _pcStatusMessage,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                const Text('컴퓨터의 추측', style: TextStyle(color: Colors.black54)),
                const SizedBox(height: 4),
                Text(
                  _pcConflict ? '---' : _currentPcGuess,
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 8,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('S: ', style: TextStyle(fontWeight: FontWeight.bold)),
                    DropdownButton<int>(
                      value: _selectedStrike,
                      items: [0, 1, 2, 3]
                          .map((e) => DropdownMenuItem(value: e, child: Text('$e')))
                          .toList(),
                      onChanged: (_pcWon || _pcConflict)
                          ? null
                          : (v) => setState(() => _selectedStrike = v ?? 0),
                    ),
                    const SizedBox(width: 20),
                    const Text('B: ', style: TextStyle(fontWeight: FontWeight.bold)),
                    DropdownButton<int>(
                      value: _selectedBall,
                      items: [0, 1, 2, 3]
                          .map((e) => DropdownMenuItem(value: e, child: Text('$e')))
                          .toList(),
                      onChanged: (_pcWon || _pcConflict)
                          ? null
                          : (v) => setState(() => _selectedBall = v ?? 0),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FilledButton(
                      onPressed: (_pcWon || _pcConflict) ? null : _submitPcResult,
                      child: const Text('결과 입력'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.tonalIcon(
                      onPressed: _resetPcGame,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('다시 시작'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: _pcHistory.length,
            itemBuilder: (context, idx) =>
                _buildRecordTile(_pcHistory[idx], _pcHistory.length - idx),
          ),
        ),
      ],
    );
  }
}

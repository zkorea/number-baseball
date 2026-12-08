import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';

typedef BeepC = Int32 Function(Uint32 dwFreq, Uint32 dwDuration);
typedef BeepDart = int Function(int dwFreq, int dwDuration);

void main() {
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: BaseballGameHome(),
  ));
}

class SoundHelper {
  static final AudioPlayer _player = AudioPlayer();
  static BeepDart? _winBeep;

  static void _playWindowsBeep(int freq, int durationMs) {
    if (!Platform.isWindows) return;
    try {
      _winBeep ??= DynamicLibrary.open('kernel32.dll')
          .lookupFunction<BeepC, BeepDart>('Beep');
      _winBeep!(freq, durationMs);
    } catch (_) {}
  }

  static Future<void> playForResult(int s, int b) async {
    HapticFeedback.lightImpact();
    if (s == 3) {
      await _playTone(523.25, 0.12);
      await Future.delayed(const Duration(milliseconds: 100));
      await _playTone(659.25, 0.12);
      await Future.delayed(const Duration(milliseconds: 100));
      await _playTone(783.99, 0.25);
    } else if (s > 0) {
      await _playTone(880.0, 0.15);
    } else if (b > 0) {
      await _playTone(523.25, 0.15);
    } else {
      await _playTone(220.0, 0.20);
    }
  }

  static Future<void> _playTone(double freq, double durationSec) async {
    try {
      const int sampleRate = 22050;
      final int numSamples = (sampleRate * durationSec).toInt();
      final ByteData data = ByteData(44 + numSamples * 2);

      void writeStr(int offset, String str) {
        for (int i = 0; i < str.length; i++) {
          data.setUint8(offset + i, str.codeUnitAt(i));
        }
      }

      writeStr(0, 'RIFF');
      data.setUint32(4, 36 + numSamples * 2, Endian.little);
      writeStr(8, 'WAVE');
      writeStr(12, 'fmt ');
      data.setUint32(16, 16, Endian.little);
      data.setUint16(20, 1, Endian.little);
      data.setUint16(22, 1, Endian.little);
      data.setUint32(24, sampleRate, Endian.little);
      data.setUint32(28, sampleRate * 2, Endian.little);
      data.setUint16(32, 2, Endian.little);
      data.setUint16(34, 16, Endian.little);
      writeStr(36, 'data');
      data.setUint32(40, numSamples * 2, Endian.little);

      for (int i = 0; i < numSamples; i++) {
        double t = i / sampleRate;
        double envelope = 1.0 - (i / numSamples);
        int sample = (sin(2 * pi * freq * t) * 16000 * envelope).toInt();
        data.setInt16(44 + i * 2, sample, Endian.little);
      }

      await _player.play(BytesSource(data.buffer.asUint8List()));
    } catch (e) {
      if (Platform.isWindows) {
        _playWindowsBeep(freq.toInt(), (durationSec * 1000).toInt());
      }
    }
  }
}

class BaseballGameHome extends StatefulWidget {
  const BaseballGameHome({super.key});

  @override
  State<BaseballGameHome> createState() => _BaseballGameHomeState();
}

class _BaseballGameHomeState extends State<BaseballGameHome> {
  int _selectedMode = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('3자리 숫자 야구 (0~9)'),
        centerTitle: true,
      ),
      // 4K 화면에서는 중앙 정렬(최대 600px), 420p 화면에서는 꽉 차게 반응형 배치
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('내가 맞추기')),
                    ButtonSegment(value: 1, label: Text('컴퓨터가 맞추기')),
                  ],
                  selected: {_selectedMode},
                  onSelectionChanged: (Set<int> newSelection) {
                    setState(() {
                      _selectedMode = newSelection.first;
                    });
                  },
                ),
              ),
              Expanded(
                child: _selectedMode == 0
                    ? const UserGuessMode()
                    : const ComputerGuessMode(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(int, int) calculateSB(String secret, String guess) {
  int s = 0;
  int b = 0;
  for (int i = 0; i < 3; i++) {
    if (secret[i] == guess[i]) {
      s++;
    } else if (secret.contains(guess[i])) {
      b++;
    }
  }
  return (s, b);
}

// 컬러 및 흑백 모니터 동시 대응 로그 모델
class GuessLog {
  final String text;
  final int s;
  final int b;
  GuessLog(this.text, this.s, this.b);

  Color get color {
    if (s == 3) return Colors.green.shade100;
    if (s > 0) return Colors.orange.shade100;
    if (b > 0) return Colors.blue.shade100;
    return Colors.grey.shade200;
  }

  // 흑백 모니터에서도 구분 가능한 테두리 두께
  double get borderWidth {
    if (s == 3) return 3.0;
    if (s > 0) return 2.0;
    if (b > 0) return 1.0;
    return 0.5;
  }

  IconData get icon {
    if (s == 3) return Icons.emoji_events;
    if (s > 0) return Icons.flash_on;
    if (b > 0) return Icons.sports_baseball;
    return Icons.close;
  }
}

// [모드 1] 내가 컴퓨터 숫자 맞추기
class UserGuessMode extends StatefulWidget {
  const UserGuessMode({super.key});

  @override
  State<UserGuessMode> createState() => _UserGuessModeState();
}

class _UserGuessModeState extends State<UserGuessMode> {
  late String _secret;
  final TextEditingController _controller = TextEditingController();
  final List<GuessLog> _logs = [];
  bool _isWon = false;

  @override
  void initState() {
    super.initState();
    _startNewGame();
  }

  void _startNewGame() {
    final digits = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9']..shuffle();
    _secret = digits.take(3).join();
    _logs.clear();
    _isWon = false;
    _controller.clear();
    setState(() {});
  }

  void _submitGuess() {
    if (_isWon) return;
    final input = _controller.text.trim();
    if (input.length != 3 ||
        !RegExp(r'^[0-9]{3}$').hasMatch(input) ||
        input.split('').toSet().length != 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('0~9 사이의 서로 다른 3자리 숫자를 입력하세요.')),
      );
      return;
    }

    final (s, b) = calculateSB(_secret, input);
    SoundHelper.playForResult(s, b);

    setState(() {
      if (s == 3) {
        _logs.insert(0, GuessLog('[★홈런] $input -> 3S 정답!', s, b));
        _isWon = true;
      } else if (s == 0 && b == 0) {
        _logs.insert(0, GuessLog('[OUT] $input -> 아웃', s, b));
      } else {
        _logs.insert(0, GuessLog('[판정] $input -> ${s}S ${b}B', s, b));
      }
      _controller.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        children: [
          const Text('0~9 중 서로 다른 3자리 숫자를 맞추세요.',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  keyboardType: TextInputType.number,
                  maxLength: 3,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: '예: 012',
                    counterText: '',
                    isDense: true,
                  ),
                  onSubmitted: (_) => _submitGuess(),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton(onPressed: _submitGuess, child: const Text('확인')),
              const SizedBox(width: 6),
              OutlinedButton(onPressed: _startNewGame, child: const Text('새 게임')),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.builder(
              itemCount: _logs.length,
              itemBuilder: (context, index) {
                final log = _logs[index];
                return Card(
                  color: log.color,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: Colors.black87, width: log.borderWidth),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: Icon(log.icon, color: Colors.black),
                    title: Text(log.text,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.black)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// [모드 2] 컴퓨터가 내 숫자 맞추기
class ComputerGuessMode extends StatefulWidget {
  const ComputerGuessMode({super.key});

  @override
  State<ComputerGuessMode> createState() => _ComputerGuessModeState();
}

class _ComputerGuessModeState extends State<ComputerGuessMode> {
  List<String> _candidates = [];
  String? _currentGuess;
  final List<GuessLog> _logs = [];
  int _s = 0;
  int _b = 0;
  bool _isFinished = false;

  @override
  void initState() {
    super.initState();
    _startNewGame();
  }

  void _startNewGame() {
    _candidates = [];
    for (int i = 0; i <= 9; i++) {
      for (int j = 0; j <= 9; j++) {
        if (i == j) continue;
        for (int k = 0; k <= 9; k++) {
          if (k == i || k == j) continue;
          _candidates.add('$i$j$k');
        }
      }
    }
    _logs.clear();
    _s = 0;
    _b = 0;
    _isFinished = false;
    _pickNextGuess();
  }

  void _pickNextGuess() {
    if (_candidates.isEmpty) {
      _currentGuess = null;
      _isFinished = true;
      SoundHelper.playForResult(0, 0);
      _logs.insert(0, GuessLog('[오류] 조건에 맞는 숫자가 없습니다! (모순)', 0, 0));
    } else {
      _currentGuess = _candidates[Random().nextInt(_candidates.length)];
    }
    setState(() {});
  }

  void _submitFeedback() {
    if (_isFinished || _currentGuess == null) return;
    if (_s + _b > 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Strike와 Ball의 합은 3을 넘을 수 없습니다.')),
      );
      return;
    }

    SoundHelper.playForResult(_s, _b);

    if (_s == 3) {
      setState(() {
        _logs.insert(0, GuessLog('[★홈런] $_currentGuess -> 3S! 컴퓨터 정답!', 3, 0));
        _isFinished = true;
      });
      return;
    }

    _logs.insert(
        0,
        GuessLog(
            '$_currentGuess -> ${_s}S ${_b}B (후보: ${_candidates.length}개)',
            _s,
            _b));
    _candidates = _candidates
        .where((cand) => calculateSB(cand, _currentGuess!) == (_s, _b))
        .toList();

    _s = 0;
    _b = 0;
    _pickNextGuess();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(12.0),
      child: Column(
        children: [
          // 420p 이하 초소형 화면에서도 상단 조작부가 짤리지 않도록 스크롤 허용
          SingleChildScrollView(
            child: Card(
              shape: RoundedRectangleBorder(
                side: const BorderSide(color: Colors.black87, width: 1.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  children: [
                    Text(
                      _currentGuess != null
                          ? '컴퓨터 추측: $_currentGuess'
                          : '게임 종료',
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Text('남은 가능성: ${_candidates.length}개'),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 16,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Strike: '),
                            DropdownButton<int>(
                              value: _s,
                              items: [0, 1, 2, 3]
                                  .map((e) => DropdownMenuItem(
                                      value: e, child: Text('$e')))
                                  .toList(),
                              onChanged: (v) => setState(() => _s = v!),
                            ),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Ball: '),
                            DropdownButton<int>(
                              value: _b,
                              items: [0, 1, 2, 3]
                                  .map((e) => DropdownMenuItem(
                                      value: e, child: Text('$e')))
                                  .toList(),
                              onChanged: (v) => setState(() => _b = v!),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ElevatedButton(
                            onPressed: _isFinished ? null : _submitFeedback,
                            child: const Text('결과 입력')),
                        const SizedBox(width: 8),
                        OutlinedButton(
                            onPressed: _startNewGame, child: const Text('새 게임')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: _logs.length,
              itemBuilder: (context, index) {
                final log = _logs[index];
                return Card(
                  color: log.color,
                  shape: RoundedRectangleBorder(
                    side: BorderSide(color: Colors.black87, width: log.borderWidth),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: ListTile(
                    dense: true,
                    leading: Icon(log.icon, color: Colors.black),
                    title: Text(log.text,
                        style: const TextStyle(color: Colors.black)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

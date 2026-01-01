import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const PuzzleApp());
}

class PuzzleApp extends StatelessWidget {
  const PuzzleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Block Puzzle',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFFFC300),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const PuzzlePage(),
    );
  }
}

enum Difficulty { easy, medium, hard }

class PuzzlePage extends StatefulWidget {
  const PuzzlePage({super.key});

  @override
  State<PuzzlePage> createState() => _PuzzlePageState();
}

class _PuzzlePageState extends State<PuzzlePage> {
  // Difficulty → grid size
  Difficulty _difficulty = Difficulty.medium;
  int _gridSize = 4; // will be updated by _applyDifficulty()

  late List<int> tiles; // 0 = empty
  int moves = 0;
  int seconds = 0;
  Timer? _timer;

  final AudioPlayer _movePlayer = AudioPlayer();
  final AudioPlayer _winPlayer = AudioPlayer();

  // NEW: hint system
  int hintsLeft = 3;
  int? _hintIndex; // index of tile currently highlighted as a hint

  @override
  void initState() {
    super.initState();
    _applyDifficulty(_difficulty);
    _shuffle();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _movePlayer.dispose();
    _winPlayer.dispose();
    super.dispose();
  }

  // ───────────────────────────────────────────
  // Difficulty handling
  // ───────────────────────────────────────────

  void _applyDifficulty(Difficulty diff) {
    _difficulty = diff;
    switch (diff) {
      case Difficulty.easy:
        _gridSize = 3;
        break;
      case Difficulty.medium:
        _gridSize = 4;
        break;
      case Difficulty.hard:
        _gridSize = 5;
        break;
    }
    tiles = List<int>.generate(_gridSize * _gridSize, (i) => i);
  }

  // ───────────────────────────────────────────
  // Puzzle logic
  // ───────────────────────────────────────────

  void _shuffle() {
    final rand = Random();

    do {
      tiles.shuffle(rand);
    } while (!_isSolvable(tiles) || _isSolved(tiles));

    setState(() {
      moves = 0;
      seconds = 0;
      hintsLeft = 3;
      _hintIndex = null;
    });

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => seconds++);
    });
  }

  bool _isSolved(List<int> list) {
    for (int i = 0; i < list.length - 1; i++) {
      if (list[i] != i + 1) return false;
    }
    return list.last == 0;
  }

  /// General solvability check for N×N sliding puzzle.
  bool _isSolvable(List<int> list) {
    final int n = _gridSize;
    int inversions = 0;

    for (int i = 0; i < list.length; i++) {
      for (int j = i + 1; j < list.length; j++) {
        if (list[i] != 0 && list[j] != 0 && list[i] > list[j]) {
          inversions++;
        }
      }
    }

    if (n.isOdd) {
      // odd grid: solvable when inversions is even
      return inversions.isEven;
    } else {
      // even grid: depend on blank row from bottom (1 = bottom)
      int blankIndex = list.indexOf(0);
      int blankRowFromBottom = n - (blankIndex ~/ n);
      // rule:
      // if blankRowFromBottom is even, inversions must be odd
      // if blankRowFromBottom is odd, inversions must be even
      if ((blankRowFromBottom.isEven && inversions.isOdd) ||
          (blankRowFromBottom.isOdd && inversions.isEven)) {
        return true;
      }
      return false;
    }
  }

  Future<void> _playMoveSound() async {
    try {
      await _movePlayer.play(AssetSource('sounds/move.mp3'));
    } catch (_) {}
  }

  Future<void> _playWinSound() async {
    try {
      await _winPlayer.play(AssetSource('sounds/win.mp3'));
    } catch (_) {}
  }

  void _onTileTap(int index) {
    final emptyIndex = tiles.indexOf(0);

    // positions
    final tileRow = index ~/ _gridSize;
    final tileCol = index % _gridSize;
    final emptyRow = emptyIndex ~/ _gridSize;
    final emptyCol = emptyIndex % _gridSize;

    final isAdjacent =
        (tileRow == emptyRow && (tileCol - emptyCol).abs() == 1) ||
        (tileCol == emptyCol && (tileRow - emptyRow).abs() == 1);

    if (!isAdjacent) return;

    setState(() {
      // swap tile with empty
      tiles[emptyIndex] = tiles[index];
      tiles[index] = 0;
      moves++;
      _hintIndex = null; // clear any existing hint
    });

    _playMoveSound();

    if (_isSolved(tiles)) {
      _timer?.cancel();
      _playWinSound();
      _showWinDialog();
    }
  }

  // NEW: use one hint – highlight a good tile to move
  void _useHint() {
    if (hintsLeft <= 0 || _isSolved(tiles)) return;

    final int n = _gridSize;
    final int emptyIndex = tiles.indexOf(0);
    final int emptyRow = emptyIndex ~/ n;
    final int emptyCol = emptyIndex % n;

    int? bestIndex;
    int bestImprovement = -999999;

    for (int i = 0; i < tiles.length; i++) {
      final value = tiles[i];
      if (value == 0) continue;

      final int tileRow = i ~/ n;
      final int tileCol = i % n;

      final bool isAdjacent =
          (tileRow == emptyRow && (tileCol - emptyCol).abs() == 1) ||
          (tileCol == emptyCol && (tileRow - emptyRow).abs() == 1);

      if (!isAdjacent) continue;

      final int goalRow = (value - 1) ~/ n;
      final int goalCol = (value - 1) % n;

      final int currentDist =
          (tileRow - goalRow).abs() + (tileCol - goalCol).abs();
      final int newDist =
          (emptyRow - goalRow).abs() + (emptyCol - goalCol).abs();

      final int improvement = currentDist - newDist;
      if (improvement > bestImprovement) {
        bestImprovement = improvement;
        bestIndex = i;
      }
    }

    // Fallback: if somehow nothing found, just highlight any neighbor of empty
    bestIndex ??= (() {
      for (int i = 0; i < tiles.length; i++) {
        if (tiles[i] == 0) continue;
        final int tileRow = i ~/ n;
        final int tileCol = i % n;
        final bool isAdjacent =
            (tileRow == emptyRow && (tileCol - emptyCol).abs() == 1) ||
            (tileCol == emptyCol && (tileRow - emptyRow).abs() == 1);
        if (isAdjacent) return i;
      }
      return null;
    })();

    if (bestIndex != null) {
      setState(() {
        _hintIndex = bestIndex;
        hintsLeft--;
      });
    }
  }

  void _showWinDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF001f3f),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Puzzle Completed!',
          style: TextStyle(
            color: Color(0xFFFFC300),
            fontWeight: FontWeight.bold,
          ),
        ),
        content: Text(
          'You solved the puzzle in\n'
          '$moves moves\n'
          'and ${_formatTime(seconds)}.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white70),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _shuffle();
            },
            child: const Text(
              'Play Again',
              style: TextStyle(
                color: Color(0xFFFFC300),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(int totalSeconds) {
    final m = totalSeconds ~/ 60;
    final s = totalSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  // ───────────────────────────────────────────
  // UI
  // ───────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final bool canUseHint = hintsLeft > 0 && !_isSolved(tiles);

    return Scaffold(
      backgroundColor: const Color(0xFF001f3f),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Title + stats card + difficulty selector
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFf5e9d8),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 10,
                      offset: Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    const Text(
                      'Block Puzzle',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF2c3e50),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.timer, color: Color(0xFF001f3f)),
                            const SizedBox(width: 4),
                            Text(
                              _formatTime(seconds),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF001f3f),
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            const Icon(
                              Icons.touch_app,
                              color: Color(0xFF001f3f),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Moves: $moves',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF001f3f),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Hints left: $hintsLeft',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF001f3f),
                          ),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _difficultyChip('Easy', Difficulty.easy),
                            const SizedBox(width: 8),
                            _difficultyChip('Medium', Difficulty.medium),
                            const SizedBox(width: 8),
                            _difficultyChip('Hard', Difficulty.hard),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // Puzzle grid
              LayoutBuilder(
                builder: (context, constraints) {
                  final size = min(constraints.maxWidth, 360.0);
                  return Container(
                    width: size,
                    height: size,
                    decoration: BoxDecoration(
                      color: const Color(0xFF0b2647),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black38,
                          blurRadius: 16,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(12),
                    child: GridView.builder(
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: _gridSize,
                        crossAxisSpacing: 4,
                        mainAxisSpacing: 4,
                      ),
                      itemCount: tiles.length,
                      itemBuilder: (context, index) {
                        final value = tiles[index];

                        if (value == 0) {
                          // empty tile: dark hole
                          return Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF001f3f),
                              borderRadius: BorderRadius.circular(14),
                            ),
                          );
                        }

                        return GestureDetector(
                          onTap: () => _onTileTap(index),
                          child: _buildNumberTile(
                            value,
                            isHint: index == _hintIndex,
                          ),
                        );
                      },
                    ),
                  );
                },
              ),

              const SizedBox(height: 24),

              // Buttons: Shuffle + Hint
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: _shuffle,
                    icon: const Icon(Icons.shuffle),
                    label: const Text(
                      'Shuffle',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFFC300),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  OutlinedButton.icon(
                    onPressed: canUseHint ? _useHint : null,
                    icon: const Icon(Icons.lightbulb_outline),
                    label: Text(
                      'Hint ($hintsLeft)',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(24),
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

  // difficulty chip widget
  Widget _difficultyChip(String label, Difficulty diff) {
    final bool selected = _difficulty == diff;
    return ChoiceChip(
      label: Text(
        label,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: selected ? Colors.black : const Color(0xFF001f3f),
        ),
      ),
      selected: selected,
      selectedColor: const Color(0xFFFFC300),
      backgroundColor: const Color(0xFFe2d2be),
      onSelected: (v) {
        if (!v || diff == _difficulty) return;
        _timer?.cancel();
        setState(() {
          _applyDifficulty(diff);
          hintsLeft = 3;
          _hintIndex = null;
        });
        _shuffle();
      },
    );
  }

  // Number tile with colorful background, highlight if it's a hint
  Widget _buildNumberTile(int value, {bool isHint = false}) {
    // palette for different numbers
    final List<Color> palette = [
      const Color(0xFFF94144),
      const Color(0xFFF3722C),
      const Color(0xFFF8961E),
      const Color(0xFFF9C74F),
      const Color(0xFF90BE6D),
      const Color(0xFF43AA8B),
      const Color(0xFF577590),
    ];

    Color tileColor = palette[(value - 1) % palette.length];
    Color textColor = Colors.white;

    if (isHint) {
      tileColor = const Color(0xFFFFC300); // highlight hint tile
      textColor = const Color(0xFF001f3f);
    }

    return Container(
      decoration: BoxDecoration(
        color: tileColor,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 4)),
        ],
      ),
      child: Center(
        child: Text(
          '$value',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
      ),
    );
  }
}

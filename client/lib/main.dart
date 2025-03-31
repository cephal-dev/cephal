import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(DynamicTextApp());
}

class DynamicTextApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Dynamic Text App',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepOrange),
      ),
      home: HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<String> textList = [''];
  List<FocusNode> focusNodes = [FocusNode()];
  List<TextStyle> textStyles = [TextStyle(fontSize: 22, color: Colors.black)];
  List<TextEditingController> controllers = [TextEditingController()];
  int currentIndex = 0;
  bool showCursor = true;
  int cursorPosition = 0;
  Timer? cursorTimer;
  bool isTextSelected = false;
  TextSelectionControls selectionControls = MaterialTextSelectionControls();

  @override
  void initState() {
    super.initState();
    focusNodes[currentIndex].requestFocus();
    startCursorTimer();
  }

  @override
  void dispose() {
    cursorTimer?.cancel();
    super.dispose();
  }

  void startCursorTimer() {
    cursorTimer = Timer.periodic(Duration(milliseconds: 500), (timer) {
      setState(() {
        showCursor = !showCursor;
      });
    });
  }

  void addNewNode(int index) {
    setState(() {
      textList.insert(index + 1, '');
      controllers.insert(index + 1, TextEditingController());
      focusNodes.insert(index + 1, FocusNode());
      textStyles.insert(
        index + 1,
        TextStyle(fontSize: 24, color: Colors.black),
      );
    });
    focusNodes[index + 1].requestFocus();
    currentIndex = index + 1;
    cursorPosition = 0;
  }

  void removeNode(int index) {
    if (textList.length > 1) {
      setState(() {
        textList.removeAt(index);
        controllers.removeAt(index);
        focusNodes.removeAt(index);
        textStyles.removeAt(index);
      });
      if (index > 0) {
        focusNodes[index - 1].requestFocus(); // Move focus back
        currentIndex = index - 1;
        cursorPosition = textList[index - 1].length;
      }
    }
  }

  void handleKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.enter) {
        addNewNode(currentIndex);
      } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
        if (textList[currentIndex] == '') {
          removeNode(currentIndex);
        } else {
          setState(() {
            textList[currentIndex] =
                textList[currentIndex].substring(0, cursorPosition - 1) +
                textList[currentIndex].substring(cursorPosition);
            cursorPosition--;
          });
        }
      } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        cursorPosition = max(0, cursorPosition - 1);
      } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        cursorPosition = cursorPosition + 1;
      } else if (event.character != null) {
        setState(() {
          textList[currentIndex] =
              textList[currentIndex].substring(0, cursorPosition) +
              event.character! +
              textList[currentIndex].substring(cursorPosition);
          cursorPosition++;
        });
      }
    }
  }

  void handleTap(TapDownDetails details, int index) {
    final textPainter = TextPainter(
      text: TextSpan(text: textList[index], style: textStyles[index]),
      textDirection: TextDirection.ltr,
      maxLines: 1000,
    )..layout();

    final tapOffset = details.localPosition.dx;

    for (int i = 0; i <= textList[index].length; i++) {
      final caretOffset = textPainter.getOffsetForCaret(
        TextPosition(offset: i),
        Rect.zero,
      );
      if (caretOffset.dx >= tapOffset) {
        setState(() {
          cursorPosition = i;
          currentIndex = index;
        });
        break;
      }
    }
  }

  Offset _calculateCursorPosition(int index) {
    final textPainter = TextPainter(
      text: TextSpan(text: textList[index], style: textStyles[index]),
      textDirection: TextDirection.ltr,
      maxLines: 1000,
    );
    textPainter.layout();

    final caretOffset = textPainter.getOffsetForCaret(
      TextPosition(offset: cursorPosition),
      Rect.fromLTWH(0, 0, textPainter.width, textPainter.height),
    );
    return caretOffset;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: KeyboardListener(
          focusNode: focusNodes[currentIndex],
          onKeyEvent: handleKeyEvent,
          child: ListView.builder(
            itemCount: textList.length,
            itemBuilder: (context, index) {
              return Padding(
                padding: const EdgeInsets.all(8.0),
                child: GestureDetector(
                  onTapDown: (details) => {handleTap(details, index)},
                  child: SelectionArea(
                    child: Stack(
                      children: [
                        Text(textList[index], style: textStyles[index]),
                        if (showCursor && index == currentIndex)
                          Positioned(
                            top: _calculateCursorPosition(index).dy,
                            left: _calculateCursorPosition(index).dx,
                            child: Container(
                              width: 2,
                              height: 28,
                              color: Colors.black,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

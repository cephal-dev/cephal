import 'dart:async';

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
  List<TextStyle> textStyles = [TextStyle(fontSize: 24)];
  List<TextEditingController> controllers = [TextEditingController()];
  int currentIndex = 0;
  bool showCursor = true;
  Timer? cursorTimer;
  bool isTextSelected = false;

  @override
  void initState() {
    super.initState();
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

  void applyHeadingStyle(int index, TextStyle style) {
    setState(() {
      textStyles[index] = style;
      isTextSelected = false; // Hide buttons after applying style
    });
  }

  void handleEnterKey(int index) {
    print("here");
    setState(() {
      textList.insert(index + 1, '');
      FocusNode newFocusNode = FocusNode();
      focusNodes.insert(index + 1, newFocusNode);
      controllers.insert(index + 1, TextEditingController());
      textStyles.insert(index + 1, TextStyle(fontSize: 24));
      currentIndex = index + 1;
      newFocusNode.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isTextSelected)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: () {
                      applyHeadingStyle(
                        currentIndex,
                        TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
                      );
                    },
                    child: Text('H1', style: TextStyle(color: Colors.black)),
                  ),
                  TextButton(
                    onPressed: () {
                      applyHeadingStyle(
                        currentIndex,
                        TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                      );
                    },
                    child: Text('H2', style: TextStyle(color: Colors.black)),
                  ),
                  TextButton(
                    onPressed: () {
                      applyHeadingStyle(currentIndex, TextStyle(fontSize: 24));
                    },
                    child: Text(
                      'Normal',
                      style: TextStyle(color: Colors.black),
                    ),
                  ),
                ],
              ),
            Expanded(
              child: ListView.builder(
                itemCount: textList.length,
                itemBuilder: (context, index) {
                  String text = textList[index];
                  FocusNode focusNode = focusNodes[index];
                  TextEditingController controller = controllers[index];
                  TextStyle style = textStyles[index];
                  return Column(
                    children: [
                      GestureDetector(
                        onTap: () {
                          setState(() {
                            currentIndex = index;
                            focusNode.requestFocus();
                            isTextSelected = false;
                          });
                        },
                        onDoubleTap: () {
                          setState(() {
                            currentIndex = index;
                            focusNode.requestFocus();
                            isTextSelected = true;
                          });
                        },
                        child: EditableText(
                            controller: controller,
                            focusNode: focusNode,
                            style: style,
                            showCursor: true,
                            cursorColor: Colors.black,
                            backgroundCursorColor: Colors.grey,
                            onSelectionChanged: (selection, cause) {
                              setState(() {
                                isTextSelected = !selection.isCollapsed;
                              });
                            },
                          ),
                        /*
                        child: KeyboardListener(
                          focusNode: focusNode,
                          autofocus: index == currentIndex,
                          onKeyEvent: (KeyEvent event) {
                            if (event is KeyDownEvent) {
                              setState(() {
                                if (event.logicalKey ==
                                    LogicalKeyboardKey.backspace) {
                                  if (text.isNotEmpty) {
                                    textList[index] = text.substring(
                                      0,
                                      text.length - 1,
                                    );
                                  } else if (textList.length > 1) {
                                    textList.removeAt(index);
                                    focusNodes.removeAt(index);
                                    textStyles.removeAt(index);
                                    currentIndex = index == 0 ? 0 : index - 1;
                                  }
                                } else if (event.logicalKey ==
                                    LogicalKeyboardKey.enter) {
                                  handleEnterKey(index);
                                } else {
                                  textList[index] += event.character ?? '';
                                }
                              });
                            }
                          },
                          child: EditableText(
                            controller: controller,
                            focusNode: focusNode,
                            style: style,
                            cursorColor: Colors.black,
                            backgroundCursorColor: Colors.grey,
                            onSelectionChanged: (selection, cause) {
                              setState(() {
                                isTextSelected = !selection.isCollapsed;
                              });
                            },
                          ),
                          
                          SelectableText(
                            text,
                            style: style,
                            showCursor: true,
                            cursorColor: Colors.black,
                            onSelectionChanged: (selection, cause) {
                              if (cause == SelectionChangedCause.longPress ||
                                  cause == SelectionChangedCause.tap) {
                                setState(() {
                                  isTextSelected = !selection.isCollapsed;
                                });
                              }
                            },
                          ),*/
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

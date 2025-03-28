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
  List<TextStyle> textStyles = [TextStyle(fontSize: 24, color: Colors.black)];
  List<TextEditingController> controllers = [TextEditingController()];
  int currentIndex = 0;
  bool showCursor = true;
  Timer? cursorTimer;
  bool isTextSelected = false;
  TextSelectionControls selectionControls = MaterialTextSelectionControls();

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
        }
    }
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
                        TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          color: Colors.black,
                        ),
                      );
                    },
                    child: Text('H1', style: TextStyle(color: Colors.black)),
                  ),
                  TextButton(
                    onPressed: () {
                      applyHeadingStyle(
                        currentIndex,
                        TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                          color: Colors.black,
                        ),
                      );
                    },
                    child: Text('H2', style: TextStyle(color: Colors.black)),
                  ),
                  TextButton(
                    onPressed: () {
                      applyHeadingStyle(
                        currentIndex,
                        TextStyle(fontSize: 24, color: Colors.black),
                      );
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
                          selectionControls: selectionControls,
                          keyboardType:
                              TextInputType.text, // Required to accept input
                          textInputAction:
                              TextInputAction
                                  .newline, // Enables Enter key behavior
                          onSelectionChanged: (selection, cause) {
                            setState(() {
                              isTextSelected = !selection.isCollapsed;
                            });
                          },
                          onChanged: (value) {
                            textList[index] = value;
                          },
                          onSubmitted: (_) => addNewNode(index),
                        ),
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

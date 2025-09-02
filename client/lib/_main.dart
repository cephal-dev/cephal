// import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// void main() {
//   runApp(DynamicTextApp());
// }

class ParagraphBlock {
  TextEditingController controller;
  ParagraphBlock(String text) : controller = TextEditingController(text: text);
}

class DynamicTextApp extends StatelessWidget {
  const DynamicTextApp({super.key});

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
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {

  final List<ParagraphBlock> blocks = [ParagraphBlock('')];
  
  List<String> textList = [''];
  List<FocusNode> focusNodes = [FocusNode()];
  List<TextStyle> textStyles = [TextStyle(fontSize: 24, color: Colors.black)];
  List<TextEditingController> controllers = [TextEditingController()];
  int currentIndex = 0;
  bool showCursor = true;
  bool isTextSelected = false;
  TextSelectionControls selectionControls = MaterialTextSelectionControls();

  @override
  void initState() {
    super.initState();
    for (var node in focusNodes) {
      node.addListener(() {
        if (node.hasFocus) {
          setState(() {
            currentIndex = focusNodes.indexOf(node);
          });
        }
      });
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  void applyHeadingStyle(int index, TextStyle style) {
    setState(() {
      textStyles[index] = style;
      isTextSelected = false; // Hide buttons after applying style
    });
  }

  void splitTextAtCursor(int index) {
    TextEditingController currentController = controllers[index];
    String text = currentController.text;
    int cursorPosition = currentController.selection.baseOffset;

    if (cursorPosition < 0 || cursorPosition >= text.length) {
      addNewNode(index); // If cursor is at the end, just create a new node
      return;
    }

    String leftText = text.substring(0, cursorPosition);
    String rightText = text.substring(cursorPosition);

    setState(() {
      textList[index] = leftText;
      currentController.text = leftText;

      textList.insert(index + 1, rightText);
      controllers.insert(index + 1, TextEditingController(text: rightText));
      focusNodes.insert(index + 1, FocusNode());
      textStyles.insert(index + 1, textStyles[index]);
    });
    focusNodes[index + 1].requestFocus();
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

  bool isBold = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Editor'),
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                isBold = !isBold;
              });
            },
            icon: Icon(Icons.format_bold),
          ),
          IconButton(onPressed: () {}, icon: Icon(Icons.format_italic)),
          IconButton(onPressed: () {}, icon: Icon(Icons.format_underline)),
          IconButton(onPressed: () {}, icon: Icon(Icons.format_strikethrough)),
        ],
      ),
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
                        behavior: HitTestBehavior.translucent,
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
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.newline,
                          enableInteractiveSelection: true,
                          selectionColor: Colors.blue.withValues(),
                          onSelectionChanged: (selection, cause) {
                            setState(() {
                              isTextSelected = !selection.isCollapsed;
                            });
                          },
                          onChanged: (value) {
                            textList[index] = value;
                          },
                          onSubmitted: (_) => splitTextAtCursor(index),
                          onEditingComplete: () {},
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

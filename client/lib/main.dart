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
  int currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(textList.length, (index) {
            String text = textList[index];
            FocusNode focusNode = focusNodes[index];
            return KeyboardListener(
              focusNode: focusNode,
              autofocus: index == currentIndex,
              onKeyEvent: (KeyEvent event) {
                if (event is KeyDownEvent) {
                  setState(() {
                    if (event.logicalKey == LogicalKeyboardKey.backspace) {
                      if (text.isNotEmpty) {
                        textList[index] = text.substring(0, text.length - 1);
                      } else if (textList.length > 1) {
                        textList.removeAt(index);
                        focusNodes.removeAt(index);
                        currentIndex = index == 0 ? 0 : index - 1;
                      }
                    } else if (event.logicalKey == LogicalKeyboardKey.enter) {
                      textList.insert(index + 1, '');
                      FocusNode newFocusNode = FocusNode();
                      focusNodes.insert(index + 1, newFocusNode);
                      currentIndex = index + 1;
                      // Request focus on the new node
                      newFocusNode.requestFocus();
                    } else {
                      textList[index] += event.character ?? '';
                    }
                  });
                }
              },
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    currentIndex = index;
                    focusNode.requestFocus();
                  });
                },
                child: Text(text, style: TextStyle(fontSize: 24)),
              ),
            );
          }),
        ),
      ),
    );
  }
}

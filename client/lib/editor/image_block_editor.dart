import 'dart:io';
import 'package:client/models/block.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class ImageBlockEditor extends StatefulWidget {
  final Block block;
  final Function(Block) onBlockUpdated;
  final Function(Block) onBlockDeleted;
  final Function(Block) onAddBlockAfter;
  final bool isFocused;
  final Function()? onFocus;

  const ImageBlockEditor({
    super.key,
    required this.block,
    required this.onBlockUpdated,
    required this.onBlockDeleted,
    required this.onAddBlockAfter,
    this.isFocused = false,
    required this.onFocus,
  });

  @override
  State<ImageBlockEditor> createState() => _ImageBlockEditorState();
}

class _ImageBlockEditorState extends State<ImageBlockEditor> {
  late TextEditingController _altTextController;
  late String _imageUrl;
  bool _isEditingAltText = false;

  @override
  void initState() {
    super.initState();
    _altTextController = TextEditingController(text: widget.block.altText);
    _imageUrl = widget.block.imageUrl ?? '';
  }

  @override
  void dispose() {
    _altTextController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);

    if (pickedFile != null) {
      setState(() {
        _imageUrl = pickedFile.path;
        _updateBlock();
      });
    }
  }

  void _updateBlock() {
    final updatedBlock = Block(
      id: widget.block.id,
      parentId: widget.block.parentId,
      content: _altTextController.text,
      type: BlockType.image,
      order: widget.block.order,
      createdAt: widget.block.createdAt,
      updatedAt: DateTime.now(),
      metadata: {
        'url': _imageUrl,
        'alt': _altTextController.text,
        'width': '',
        'height': '',
      },
    );
    widget.onBlockUpdated(updatedBlock);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onFocus ?? () {},
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(
            color: widget.isFocused ? Colors.blue : Colors.grey[300]!,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Block type indicator
            Text(
              'Image',
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey[600],
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            
            // Image display or placeholder
            if (_imageUrl.isNotEmpty) ...[
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: _imageUrl.startsWith('http')
                        ? Image.network(
                            _imageUrl,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: 200,
                            errorBuilder: (context, error, stackTrace) => Container(
                              width: double.infinity,
                              height: 200,
                              color: Colors.grey[200],
                              child: const Center(
                                child: Icon(Icons.broken_image, size: 50, color: Colors.grey),
                              ),
                            ),
                            loadingBuilder: (context, child, loadingProgress) {
                              if (loadingProgress == null) return child;
                              return Container(
                                width: double.infinity,
                                height: 200,
                                color: Colors.grey[200],
                                child: Center(
                                  child: CircularProgressIndicator(
                                    value: loadingProgress.expectedTotalBytes != null
                                        ? loadingProgress.cumulativeBytesLoaded / loadingProgress.expectedTotalBytes!
                                        : null,
                                  ),
                                ),
                              );
                            },
                          )
                        : Image.file(
                            File(_imageUrl),
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: 200,
                            errorBuilder: (context, error, stackTrace) => Container(
                              width: double.infinity,
                              height: 200,
                              color: Colors.grey[200],
                              child: const Center(
                                child: Icon(Icons.broken_image, size: 50, color: Colors.grey),
                              ),
                            ),
                          ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit, size: 20),
                          onPressed: () => setState(() => _isEditingAltText = !_isEditingAltText),
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete, size: 20),
                          onPressed: () => widget.onBlockDeleted(widget.block),
                          color: Colors.white,
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.red,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_isEditingAltText) ...[
                TextField(
                  controller: _altTextController,
                  decoration: InputDecoration(
                    hintText: 'Alt text (for accessibility)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onSubmitted: (_) => _updateBlock(),
                  onChanged: (_) => _updateBlock(),
                ),
                const SizedBox(height: 4),
              ],
            ] else ...[
              // Placeholder for when no image is selected
              GestureDetector(
                onTap: _pickImage,
                child: Container(
                  height: 100,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey[300]!, width: 2),
                    borderRadius: BorderRadius.circular(8),
                    color: Colors.grey[50],
                  ),
                  child: const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_photo_alternate, size: 32, color: Colors.grey),
                        SizedBox(height: 8),
                        Text('Click to add image', style: TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            
            // Alt text display (when not editing)
            if (_imageUrl.isNotEmpty && !_isEditingAltText && widget.block.altText.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                widget.block.altText,
                style: const TextStyle(fontSize: 12, color: Colors.grey, fontStyle: FontStyle.italic),
              ),
            ],
            
            // Action buttons
            const SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.add, size: 20),
                  onPressed: () => widget.onAddBlockAfter(widget.block),
                  tooltip: 'Add block after',
                ),
                if (_imageUrl.isEmpty) ...[
                  IconButton(
                    icon: const Icon(Icons.image, size: 20),
                    onPressed: _pickImage,
                    tooltip: 'Pick image',
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

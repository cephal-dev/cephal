/// What a block's context menu (right-click, long press) can ask for. The
/// editor page carries them out, see `Editor` (FR-10.1, FR-10.2, FR-10.4).
enum RefactorAction { moveBlock, promoteBlock, splitNote, takeOutOfNote }

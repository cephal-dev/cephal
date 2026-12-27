// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Cephal';

  @override
  String get notes => 'Notes';

  @override
  String get untitled => 'Untitled';

  @override
  String get cancel => 'Cancel';

  @override
  String get delete => 'Delete';

  @override
  String get create => 'Create';

  @override
  String get rename => 'Rename';

  @override
  String get renameFile => 'Rename the file';

  @override
  String get link => 'Link';

  @override
  String get remove => 'Remove';

  @override
  String get tags => 'Tags';

  @override
  String get back => 'Back';

  @override
  String get clear => 'Clear';

  @override
  String get search => 'Search…';

  @override
  String removeTagFilter(String tag) {
    return 'Remove #$tag';
  }

  @override
  String noResultsFor(String query) {
    return 'No results for \"$query\"';
  }

  @override
  String get createFolder => 'Create folder';

  @override
  String get enterFolderName => 'Folder name';

  @override
  String failedToCreateFolder(String error) {
    return 'Failed to create folder: $error';
  }

  @override
  String get toggleTheme => 'Toggle theme';

  @override
  String get toggleView => 'Toggle view';

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'System language';

  @override
  String get moveTo => 'Move to…';

  @override
  String movedToFolder(String folder) {
    return 'Moved to “$folder”';
  }

  @override
  String get edgeZoneHint => 'Let go to put it here, or hold to open';

  @override
  String edgeDropHere(String folder) {
    return 'Let go to put it in “$folder”';
  }

  @override
  String get moveToTitle => 'Move to a folder';

  @override
  String get moveToFolderOrNote => 'Move to a folder or a note';

  @override
  String get moveIntoNote => 'Into a note…';

  @override
  String get moveIntoNoteHint => 'Put it in which note?';

  @override
  String get createNoteDrop => 'Create a note';

  @override
  String get createNoteDone => 'Note created';

  @override
  String get newNote => 'New note';

  @override
  String get quickNoteInbox => 'Quick note (Inbox)';

  @override
  String get addImage => 'Add image';

  @override
  String get addPdf => 'Add PDF';

  @override
  String get zoomIn => 'Zoom +';

  @override
  String get zoomOut => 'Zoom -';

  @override
  String updatedOn(String date) {
    return 'Updated: $date';
  }

  @override
  String get pdfTapToOpen => 'PDF · Tap to open';

  @override
  String get tapToOpen => 'Tap to open';

  @override
  String get imageNotFound => 'Image not found';

  @override
  String get previewUnavailable => 'Preview unavailable';

  @override
  String get backlinks => 'Backlinks';

  @override
  String get unlinkedMentions => 'Unlinked mentions';

  @override
  String get titleAlreadyUsed => 'Title already used';

  @override
  String titleAlreadyUsedBody(String title) {
    return 'A note titled \"$title\" already exists. Note titles must be unique.';
  }

  @override
  String get editTitle => 'Edit title';

  @override
  String renameTo(String title) {
    return 'Rename to \"$title\"';
  }

  @override
  String get enterTitle => 'Enter title here';

  @override
  String renameTag(String tag) {
    return 'Rename #$tag';
  }

  @override
  String nestedTagsFollow(String tag) {
    return 'Nested tags (#$tag/...) follow';
  }

  @override
  String get invalidTag => 'Letters, digits, _ - and /';

  @override
  String deleteTagTitle(String tag) {
    return 'Delete #$tag?';
  }

  @override
  String deleteTagBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '1 block',
    );
    return 'The tag is removed from $_temp0 (nested tags included). The words stay as plain text.';
  }

  @override
  String get noTagsYet => 'No tags yet. Type #idea in a note to create one.';

  @override
  String get nothingUsesTag => 'Nothing uses this tag.';

  @override
  String get noteCopiedAsMarkdown => 'Note copied as Markdown';

  @override
  String referencedInBlocks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '1 block',
    );
    return 'Referenced in $_temp0';
  }

  @override
  String get deleteReferencedBlockTitle => 'Delete a referenced block?';

  @override
  String deleteReferencedBlockBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks. Those references will show \"Deleted block\".',
      one: '1 block. That reference will show \"Deleted block\".',
    );
    return 'This block is referenced in $_temp0';
  }

  @override
  String get deleteReferencedContentTitle => 'Delete referenced content?';

  @override
  String deleteReferencedContentBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count blocks elsewhere. Those references will show \"Deleted block\".',
      one: '1 block elsewhere. That reference will show \"Deleted block\".',
    );
    return 'Blocks in this item are referenced in $_temp0';
  }

  @override
  String get noteNotFound => 'Note not found';

  @override
  String noteNotFoundBody(String title) {
    return 'No note is titled \"$title\". Create it?';
  }

  @override
  String get removeReference => 'Remove reference';

  @override
  String get reference => 'Reference';

  @override
  String get thisNote => 'This note';

  @override
  String get deletedBlock => 'Deleted block';

  @override
  String get noNotesFound => 'No notes found';

  @override
  String get typeToSearchBlocks => 'Type to search blocks';

  @override
  String get noBlocksFound => 'No blocks found';

  @override
  String get heading1 => 'Heading 1';

  @override
  String get heading2 => 'Heading 2';

  @override
  String get heading3 => 'Heading 3';

  @override
  String get slashText => 'Text';

  @override
  String get slashTextHint => 'Plain paragraph';

  @override
  String get slashH1Hint => 'Big section heading';

  @override
  String get slashH2Hint => 'Medium section heading';

  @override
  String get slashH3Hint => 'Small section heading';

  @override
  String get slashBulleted => 'Bulleted list';

  @override
  String get slashBulletedHint => 'A list item with a bullet';

  @override
  String get slashNumbered => 'Numbered list';

  @override
  String get slashNumberedHint => 'A list item with a number';

  @override
  String get slashQuote => 'Quote';

  @override
  String get slashQuoteHint => 'Set a passage apart';

  @override
  String get slashCode => 'Code';

  @override
  String get slashCodeHint => 'Monospace block, Enter adds a line';

  @override
  String get slashImage => 'Image';

  @override
  String get slashImageHint => 'Insert a picture from a file';

  @override
  String get slashPdf => 'PDF';

  @override
  String get slashPdfHint => 'Insert a PDF from a file';

  @override
  String get nothingToSave => 'Nothing to save from this share';

  @override
  String savedToInbox(int saved, String inbox, int skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '$saved items',
      one: '1 item',
    );
    String _temp1 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ' ($skipped unsupported skipped)',
      zero: '',
    );
    return 'Saved $_temp0 to $inbox$_temp1';
  }

  @override
  String get welcomeTitle => 'Welcome to Cephal';

  @override
  String get linkingTitle => 'Linking and organising';

  @override
  String get gettingStarted => 'Getting started';

  @override
  String get inbox => 'Inbox';

  @override
  String get dataChoiceTitle => 'Which notes should Cephal open?';

  @override
  String dataChoiceBody(String folder) {
    return 'Several sets of notes were found on this computer. Cephal now keeps your notes in one folder: $folder. Nothing is deleted or overwritten: the sets you do not choose stay where they are, and notes replaced in that folder are renamed beside it (data-before-…).';
  }

  @override
  String get dataChoiceCurrent => 'Notes in the Cephal folder';

  @override
  String get dataChoiceFound => 'Notes found in another folder';

  @override
  String dataChoiceDetails(int notes, int attachments) {
    String _temp0 = intl.Intl.pluralLogic(
      notes,
      locale: localeName,
      other: '$notes notes',
      one: '1 note',
      zero: 'No note',
    );
    String _temp1 = intl.Intl.pluralLogic(
      attachments,
      locale: localeName,
      other: '$attachments attachments',
      one: '1 attachment',
      zero: 'no attachment',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String dataChoiceLastChange(String date) {
    return 'Last change: $date';
  }

  @override
  String get dataChoiceUnreadable => 'This database could not be read';

  @override
  String get dataChoiceUse => 'Use these notes';

  @override
  String get dataMoveFailedTitle => 'Your notes could not be moved';

  @override
  String dataMoveFailedBody(String folder) {
    return 'Cephal opens them where they are, in $folder, and will try again at the next start.';
  }

  @override
  String get dataMoveFailedContinue => 'Continue';

  @override
  String get backupMenu => 'Backup, import and export';

  @override
  String get importMarkdown => 'Import Markdown files…';

  @override
  String get exportEverything => 'Export everything as Markdown…';

  @override
  String get exportTooltip => 'Export as Markdown';

  @override
  String get exportDialogTitle => 'Export as Markdown';

  @override
  String exportDone(int notes) {
    String _temp0 = intl.Intl.pluralLogic(
      notes,
      locale: localeName,
      other: '$notes notes exported',
      one: '1 note exported',
      zero: 'Exported',
    );
    return '$_temp0';
  }

  @override
  String get exportFailed => 'The export failed';

  @override
  String get backupCreate => 'Back up everything…';

  @override
  String get backupRestore => 'Restore a backup…';

  @override
  String get backupSaveDialogTitle => 'Save the backup';

  @override
  String backupDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attachments',
      one: '1 attachment',
      zero: 'no attachment',
    );
    return 'Backup saved ($_temp0)';
  }

  @override
  String get backupFailed => 'The backup failed';

  @override
  String get restoreConfirmTitle => 'Restore a backup?';

  @override
  String get restoreConfirmBody =>
      'All your notes and attachments will be replaced by the content of the backup. This cannot be undone: back up first if you want to keep the current ones.';

  @override
  String get restoreAction => 'Restore';

  @override
  String get restoreDone => 'Backup restored';

  @override
  String get restoreDoneFromTree =>
      'Backup restored from cephal.json (the database in the archive was unusable)';

  @override
  String importDone(int notes, int folders, int skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      notes,
      locale: localeName,
      other: '$notes notes imported',
      one: '1 note imported',
      zero: 'Nothing imported',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: ' in $folders new folders',
      one: ' in 1 new folder',
      zero: '',
    );
    String _temp2 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ' ($skipped files that are not Markdown skipped)',
      one: ' (1 file that is not Markdown skipped)',
      zero: '',
    );
    return '$_temp0$_temp1$_temp2';
  }

  @override
  String get importFailed => 'The import failed';

  @override
  String get restoreNotABackup => 'This file is not a Cephal backup';

  @override
  String get restoreTooNew =>
      'This backup comes from a newer version of Cephal';

  @override
  String get restoreCorrupt => 'The database in this backup is damaged';

  @override
  String get restoreFailed =>
      'The restore failed, your notes were left as they were';

  @override
  String get refactorMenu => 'Reorganise';

  @override
  String get moveBlockAction => 'Move block to…';

  @override
  String get promoteBlockAction => 'Turn block into a note…';

  @override
  String get splitNoteAction => 'Split note here…';

  @override
  String get mergeNoteAction => 'Merge a note into this one…';

  @override
  String get pickNoteMoveTitle => 'Move to which note?';

  @override
  String get pickNoteMergeTitle => 'Merge which note into this one?';

  @override
  String get pickNoteEmpty => 'No note found';

  @override
  String get newNoteTitleLabel => 'Title of the new note';

  @override
  String get promoteDialogTitle => 'Turn into a note';

  @override
  String get splitDialogTitle => 'Split the note';

  @override
  String refactorMoved(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '1 block',
    );
    return 'Moved $_temp0 to “$title”';
  }

  @override
  String refactorCreated(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '1 block',
    );
    return 'Created the note “$title” with $_temp0';
  }

  @override
  String refactorMerged(String title) {
    return '“$title” merged into this note';
  }

  @override
  String get refactorUndo => 'Undo';

  @override
  String get refactorUndone => 'Undone';

  @override
  String get refactorTitleBlock =>
      'The first block is the title of the note: it cannot be moved.';

  @override
  String get refactorTitleTaken => 'A note with this title already exists.';

  @override
  String get refactorEmptyTitle => 'The title cannot be empty.';

  @override
  String get refactorNothing => 'There is nothing to do here.';

  @override
  String get refactorFailed => 'The change failed, nothing was modified';

  @override
  String mergeConfirmTitle(String title) {
    return 'Merge “$title” here?';
  }

  @override
  String mergeConfirmBody(String title) {
    return 'All its blocks are added at the end of this note, the links to it point here, and the note “$title” is deleted. You can undo right after.';
  }

  @override
  String get mergeAction => 'Merge';

  @override
  String get trashTitle => 'Trash';

  @override
  String get trashEmpty => 'The trash is empty';

  @override
  String get trashEmptyHint =>
      'Deleted notes, folders, images and PDFs stay here for 30 days before they are erased.';

  @override
  String get trashRestore => 'Restore';

  @override
  String get trashDeleteForever => 'Delete forever';

  @override
  String get trashEmptyAction => 'Empty the trash';

  @override
  String get trashEmptyConfirmTitle => 'Empty the trash?';

  @override
  String trashEmptyConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count items',
      one: '1 item',
    );
    return '$_temp0 will be erased for good, with the files they hold. This cannot be undone.';
  }

  @override
  String trashPurgeConfirmTitle(String title) {
    return 'Delete “$title” forever?';
  }

  @override
  String get trashPurgeConfirmBody => 'It cannot be restored afterwards.';

  @override
  String get trashHome => 'Home';

  @override
  String trashBlockCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '1 block',
    );
    return '$_temp0';
  }

  @override
  String trashDeletedOn(String date) {
    return 'Deleted $date';
  }

  @override
  String trashErasedIn(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'erased in $days days',
      one: 'erased tomorrow',
      zero: 'erased today',
    );
    return '$_temp0';
  }

  @override
  String trashRestored(String title) {
    return 'Restored “$title”';
  }

  @override
  String trashRestoredRenamed(String title) {
    return 'Restored as “$title”: its title was taken';
  }

  @override
  String trashRestoredInNewNote(String title) {
    return 'Its note is gone: restored in the new note “$title”';
  }

  @override
  String get movedToTrash => 'Moved to the trash';

  @override
  String get undo => 'Undo';

  @override
  String get trashFailed => 'The trash could not be updated';

  @override
  String get autoBackupMenu => 'Automatic backup…';

  @override
  String get autoBackupTitle => 'Automatic backup';

  @override
  String get autoBackupSwitch => 'Back up every day';

  @override
  String get autoBackupSwitchHint =>
      'One backup a day when the app is open, the last few kept.';

  @override
  String get autoBackupFolder => 'Backup folder';

  @override
  String get autoBackupFolderDefault => 'App storage (the default)';

  @override
  String get autoBackupFolderChoose => 'Choose…';

  @override
  String get autoBackupFolderReset => 'Use the default';

  @override
  String get autoBackupFolderNotWritable =>
      'Cephal cannot write in this folder';

  @override
  String get autoBackupKeep => 'Keep the last backups';

  @override
  String autoBackupKeepCount(int count) {
    return '$count backups';
  }

  @override
  String autoBackupLast(String date) {
    return 'Last backup: $date';
  }

  @override
  String get autoBackupNever => 'No backup made yet';

  @override
  String get autoBackupNow => 'Back up now';

  @override
  String get autoBackupRunning => 'Backing up…';

  @override
  String get autoBackupNowDone => 'Backup made';

  @override
  String get autoBackupFailed => 'The automatic backup failed';

  @override
  String autoBackupFailedDetail(String reason) {
    return 'The automatic backup failed: $reason';
  }

  @override
  String get autoBackupSettings => 'Settings';

  @override
  String get dismiss => 'Dismiss';

  @override
  String get autoBackupSameDevice =>
      'Backups in the app\'s own storage protect against a mistake, not against losing the device. Choose another folder (a synced one, an external drive) for that.';

  @override
  String get historyTitle => 'History';

  @override
  String get historyTooltip => 'Version history';

  @override
  String get undoTooltip => 'Undo (Ctrl+Z)';

  @override
  String get redoTooltip => 'Redo (Ctrl+Shift+Z)';

  @override
  String get historyEmpty => 'No earlier version yet';

  @override
  String get historyEmptyHint =>
      'A note keeps its earlier versions for 30 days, once you have changed it.';

  @override
  String historyBlocks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocks',
      one: '1 block',
    );
    return '$_temp0';
  }

  @override
  String get historyBeforeRestore => 'Before a restore';

  @override
  String historyVersionOf(String date) {
    return 'Version of $date';
  }

  @override
  String get historyNoChange => 'This version is the same as the note now.';

  @override
  String get historyShowSame => 'Show unchanged blocks';

  @override
  String historyHiddenSame(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unchanged blocks hidden',
      one: '1 unchanged block hidden',
    );
    return '$_temp0';
  }

  @override
  String get historyThen => 'Then';

  @override
  String get historyNow => 'Now';

  @override
  String get historyChanged => 'Changed: the old text comes back';

  @override
  String get historyComesBack => 'Comes back';

  @override
  String get historyRemoved =>
      'Removed (it stays in the version kept before the restore)';

  @override
  String get historyRestore => 'Restore this version';

  @override
  String get historyRestoreConfirmTitle => 'Restore this version?';

  @override
  String historyRestoreConfirmBody(String date) {
    return 'The note goes back to its state of $date. Its present state is kept in the history first, so you can come back to it.';
  }

  @override
  String historyRestored(String date) {
    return 'Restored the version of $date';
  }

  @override
  String get historyFailed =>
      'The version could not be restored, nothing was changed';

  @override
  String get slashTodo => 'To-do';

  @override
  String get slashTodoHint => 'A checkbox item you can tick';

  @override
  String get dueSet => 'Set due date…';

  @override
  String get dueRemove => 'Remove due date';

  @override
  String get dueTimeHelp => 'Add a time? Cancel keeps the date alone';

  @override
  String get tasksTitle => 'Tasks';

  @override
  String get tasksEmpty => 'No open task';

  @override
  String get tasksEmptyHint =>
      'Write \"[ ] \" at the start of a block (or / then To-do) to add one. They all appear here, by note.';

  @override
  String get tasksShowDone => 'Show checked tasks';

  @override
  String get tasksAllTags => 'All tags';

  @override
  String get tasksTagFilter => 'Tag';

  @override
  String get tasksOverdue => 'overdue';

  @override
  String tasksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks',
      one: '1 task',
    );
    return '$_temp0';
  }

  @override
  String get reminderTitle => 'Task due';

  @override
  String get remindersSwitch => 'Remind me of due tasks';

  @override
  String get remindersSwitchHint =>
      'A notification at the due time, or at 9:00 for a date alone.';

  @override
  String get remindersDenied =>
      'Notifications are blocked for Cephal: allow them in the system settings, then tap here.';

  @override
  String get remindersChannelName => 'Task reminders';

  @override
  String get remindersChannelDescription =>
      'Notifications for the due dates of your tasks';

  @override
  String get findTooltip => 'Find and replace';

  @override
  String get findHint => 'Find in the note';

  @override
  String get replaceHint => 'Replace with';

  @override
  String get findNoResults => 'No results';

  @override
  String findCount(int current, int total) {
    return '$current of $total';
  }

  @override
  String get findPrevious => 'Previous (Shift+Enter)';

  @override
  String get findNext => 'Next (Enter)';

  @override
  String get findMatchCase => 'Match case';

  @override
  String get findToggleReplace => 'Replace';

  @override
  String get findClose => 'Close (Escape)';

  @override
  String get replaceOneAction => 'Replace';

  @override
  String get replaceAllAction => 'Replace all';

  @override
  String replacedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count occurrences replaced',
      one: '1 occurrence replaced',
    );
    return '$_temp0';
  }

  @override
  String get historyBeforeReplace => 'Before a replace all';

  @override
  String get historyBeforeSync => 'Before a sync';

  @override
  String get pin => 'Pin to the top';

  @override
  String get pinShort => 'Pin';

  @override
  String get unpin => 'Unpin';

  @override
  String get pinnedSection => 'Pinned (drag to reorder)';

  @override
  String get todayNote => 'Today\'s note (Ctrl/Cmd+D)';

  @override
  String get settingsMenu => 'Settings';

  @override
  String get dailyFormatMenu => 'Title of the daily note…';

  @override
  String get dailyFormatTitle => 'Title of the daily note';

  @override
  String get dailyFormatHint =>
      'The notes of the journal already made change too, with the links to them. A title of your own stays.';

  @override
  String dailyFormatDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes of the journal renamed',
      one: '1 note of the journal renamed',
      zero: 'Title changed for the next days',
    );
    return '$_temp0';
  }

  @override
  String get save => 'Save';

  @override
  String get propertiesTooltip => 'Aliases and properties';

  @override
  String get propertiesNeedText =>
      'Type something in the note first: an empty note is not kept.';

  @override
  String get aliasesTitle => 'Aliases';

  @override
  String get aliasesHint =>
      'Other names of this note: [[an alias]] is a link to it.';

  @override
  String get aliasAddHint => 'Add an alias';

  @override
  String get aliasAdd => 'Add';

  @override
  String get aliasRemove => 'Remove this alias (its links become unresolved)';

  @override
  String get aliasRenameTitle => 'Rename the alias';

  @override
  String get aliasRenameHint => 'The links written with it are rewritten.';

  @override
  String get aliasEmpty => 'An alias cannot be empty.';

  @override
  String get aliasInvalid => 'An alias cannot hold [ or ].';

  @override
  String get aliasAlreadyThisNote =>
      'This is already the title or an alias of this note.';

  @override
  String get aliasTaken => 'Another note already has this title or alias.';

  @override
  String aliasOf(String title) {
    return 'alias of $title';
  }

  @override
  String get propertiesTitle => 'Properties';

  @override
  String get propertiesEmpty => 'No property yet.';

  @override
  String get propertyAdd => 'Add a property';

  @override
  String get propertyEdit => 'Edit the property';

  @override
  String get propertyDelete => 'Delete the property';

  @override
  String get propertyKey => 'Name';

  @override
  String get propertyValue => 'Value';

  @override
  String get propertyKeyEmpty => 'Give the property a name.';

  @override
  String get propertyKeyTaken => 'This name is already used.';

  @override
  String get newFromTemplate => 'New note from a template';

  @override
  String get templatePickTitle => 'New note from a template';

  @override
  String get templatesEmpty =>
      'No template yet. A template is a note of the Templates folder: write one there, then pick it here.';

  @override
  String get templatesOpenFolder => 'Templates folder';

  @override
  String templatesPlaceholders(String placeholders) {
    return 'In a template, $placeholders are filled in.';
  }

  @override
  String get dailyTemplateMenu => 'Daily note template…';

  @override
  String get dailyTemplateTitle => 'Template of the daily note';

  @override
  String get dailyTemplateNone => 'None (one empty paragraph)';

  @override
  String get dailyTemplateHint =>
      'Used for the next days; the notes already made stay as they are.';

  @override
  String get sidebarFold => 'Fold the menu';

  @override
  String get sidebarExpand => 'Unfold the menu';

  @override
  String get sidebarToday => 'Today\'s note';

  @override
  String get sortMenu => 'Sort';

  @override
  String get sortManual => 'Manual order';

  @override
  String get sortTitle => 'Title (A to Z)';

  @override
  String get sortCreated => 'Newest first';

  @override
  String get sortModified => 'Last modified';

  @override
  String get sortManualShort => 'Manual';

  @override
  String get sortTitleShort => 'Title';

  @override
  String get sortCreatedShort => 'Created';

  @override
  String get sortModifiedShort => 'Modified';

  @override
  String get viewAsList => 'List view';

  @override
  String get viewAsGrid => 'Grid view';

  @override
  String get themeDark => 'Dark theme';

  @override
  String get themeLight => 'Light theme';

  @override
  String get breadcrumbMore => 'Other folders of the path';

  @override
  String get moreActions => 'More';

  @override
  String get emptyFolder => 'Nothing here yet';

  @override
  String get emptyFolderHint =>
      'Create a note with the button at the bottom right, or drag notes and folders here.';

  @override
  String get emptyFolderHintList =>
      'Write a note with the button at the bottom right. Hold it (or right-click it) for a folder, a file and more. You can also drag notes and folders here.';

  @override
  String removePropertyFilter(String filter) {
    return 'Remove the filter $filter';
  }

  @override
  String get semanticMenu => 'Semantic search…';

  @override
  String get semanticTitle => 'Semantic search';

  @override
  String get semanticExplain =>
      'Finds notes by what they mean, not only by their words, and shows the related notes under each note. Everything runs on this device.';

  @override
  String get semanticSwitch => 'Search by meaning';

  @override
  String get semanticDownloadTitle => 'Download the model?';

  @override
  String semanticDownloadBody(String size, String host) {
    return 'Semantic search needs a language model of $size MB (granite-embedding, by IBM, reads French and English), downloaded once from $host. After that it works without a network, and no text leaves your device.';
  }

  @override
  String get semanticDownloadAction => 'Download and turn on';

  @override
  String semanticModelChanged(String size) {
    return 'Search by meaning has a new model that understands French as well as English. The old one and its index were removed. Turn it on again to download the new model ($size MB).';
  }

  @override
  String semanticDownloading(int percent) {
    return 'Downloading the model… $percent %';
  }

  @override
  String get semanticDownloadFailed =>
      'The model could not be downloaded. Check the connection and try again.';

  @override
  String semanticIndexing(int done, int total) {
    return 'Reading your notes: $done of $total passages';
  }

  @override
  String semanticReady(int blocks, int notes) {
    return '$blocks passages of $notes notes are indexed';
  }

  @override
  String get semanticOffBody =>
      'Turned off, no index is kept and nothing is computed.';

  @override
  String semanticDeleteModel(String size) {
    return 'Delete the downloaded model ($size MB)';
  }

  @override
  String get semanticResultsTitle => 'Close in meaning';

  @override
  String semanticMatchPassage(String text) {
    return 'Closest passage: $text';
  }

  @override
  String get semanticMatchTitle => 'Its title is the closest';

  @override
  String semanticSimilarity(int percent) {
    return 'Semantic match, $percent % similar';
  }

  @override
  String get relatedNotes => 'Related notes';

  @override
  String get matchWords => 'Words';

  @override
  String matchMeaning(int percent) {
    return 'Meaning · $percent %';
  }

  @override
  String get matchBoth => 'Words + meaning';

  @override
  String get matchWordsTooltip => 'Found by its words';

  @override
  String get localGraphTooltip => 'Local graph';

  @override
  String get localGraphTitle => 'Local graph';

  @override
  String get globalGraphTitle => 'Graph';

  @override
  String graphDepth(int levels) {
    String _temp0 = intl.Intl.pluralLogic(
      levels,
      locale: localeName,
      other: '$levels levels',
      one: '1 level',
    );
    return '$_temp0';
  }

  @override
  String get graphLinks => 'Links';

  @override
  String get graphReferences => 'References';

  @override
  String get graphTags => 'Tags';

  @override
  String get graphNoLinks =>
      'No links yet: link this note to others with [[ ]], or give it a tag.';

  @override
  String get graphOpen => 'Open';

  @override
  String get graphCentre => 'Centre here';

  @override
  String get graphNeighbours => 'Neighbours';

  @override
  String graphConnections(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count connections',
      one: '1 connection',
      zero: 'No connection',
    );
    return '$_temp0';
  }

  @override
  String graphSemantics(int notes, int edges) {
    return 'Graph of $notes notes and $edges connections';
  }

  @override
  String get graphPreviousCentre => 'Previous centre';

  @override
  String graphSampled(int shown, int total) {
    return 'The $shown most linked notes out of $total';
  }

  @override
  String graphNoteCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes',
      one: '1 note',
    );
    return '$_temp0';
  }

  @override
  String get graphTimeAny => 'Any time';

  @override
  String get graphTimeWeek => 'Last 7 days';

  @override
  String get graphTimeMonth => 'Last 30 days';

  @override
  String get graphTimeYear => 'Last year';

  @override
  String get graphTagFilter => 'Tags';

  @override
  String get graphTagFilterTitle => 'Show the notes with these tags';

  @override
  String get graphEmpty => 'No note matches these filters.';

  @override
  String get graphClearFilters => 'Clear the filters';

  @override
  String get graphApply => 'Apply';

  @override
  String get switcherHint => 'Go to a note…';

  @override
  String get switcherRecent => 'Changed last';

  @override
  String get switcherEmpty => 'No note has that name.';

  @override
  String switcherAlias(String alias) {
    return 'also $alias';
  }

  @override
  String get shortcutsTitle => 'Keyboard shortcuts';

  @override
  String get shortcutsMenu => 'Keyboard shortcuts';

  @override
  String get keyShift => 'Shift';

  @override
  String get keyEnter => 'Enter';

  @override
  String get keyBackspace => 'Backspace at the start';

  @override
  String get shortcutNewNote => 'New quick note, in the Inbox';

  @override
  String get shortcutToday => 'Note of today';

  @override
  String get shortcutGoTo => 'Go to a note by its name';

  @override
  String get shortcutSearch => 'Search (home) or find in the note';

  @override
  String get shortcutHelp => 'This list';

  @override
  String get shortcutSplit => 'Cut the block at the cursor';

  @override
  String get shortcutMerge => 'Join the block to the one above';

  @override
  String get shortcutMoveBlock => 'Move the block up or down';

  @override
  String get shortcutUndo => 'Undo, redo';

  @override
  String get shortcutStyles => 'Bold, italic, inline code';

  @override
  String get shortcutStrikeHighlight => 'Strikethrough, highlight';

  @override
  String get shortcutSelectAcross =>
      'Select text over several blocks (also by dragging the mouse, or Shift+click)';

  @override
  String get shortcutSelectAll => 'Select the whole note, copy it as Markdown';

  @override
  String get dropOnNoteTitle => 'Drop on a note to move the block there';

  @override
  String get dropOtherNote => 'Another note…';

  @override
  String get outlineTitle => 'Outline';

  @override
  String get outlineTooltip => 'Outline of the note';

  @override
  String get focusModeTooltip => 'Focus mode (F11)';

  @override
  String get focusModeExit => 'Leave focus mode (Esc)';

  @override
  String statsWords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count words',
      one: '1 word',
    );
    return '$_temp0';
  }

  @override
  String statsCharacters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count characters',
      one: '1 character',
    );
    return '$_temp0';
  }

  @override
  String statsReading(int minutes) {
    return '$minutes min read';
  }

  @override
  String statsSelection(String stats) {
    return 'Selection: $stats';
  }

  @override
  String get linkPreviewOpen => 'Open';

  @override
  String get linkPreviewEmpty => 'This note is empty.';

  @override
  String linkPreviewHeadingMissing(String heading) {
    return 'The heading “$heading” is no longer in this note.';
  }

  @override
  String get linkPreviewNotFound => 'No note has this title yet.';

  @override
  String linkHeadingsOf(String title) {
    return 'Headings of $title';
  }

  @override
  String get linkNoHeadings => 'No heading matches';

  @override
  String get shortcutFocusMode => 'Focus mode';

  @override
  String get shortcutBackHome => 'Leave the note for the home screen';

  @override
  String get linkPreviewAction => 'Preview the note';

  @override
  String get spellAddToDictionary => 'Add to dictionary';

  @override
  String get spellCheckTitle => 'Spell check';

  @override
  String get spellCheckEnable => 'Check spelling';

  @override
  String get spellCheckLanguagesHint =>
      'A word known in any of these languages is correct.';

  @override
  String get spellCheckUnavailable =>
      'No spell checker or dictionary was found on this device.';

  @override
  String get spellCheckPersonal => 'Personal dictionary';

  @override
  String get spellCheckPersonalEmpty => 'No word added yet.';

  @override
  String get spellLanguageFr => 'French';

  @override
  String get spellLanguageEn => 'English';

  @override
  String get spellLanguageDe => 'German';

  @override
  String get spellLanguageEs => 'Spanish';

  @override
  String get spellLanguageIt => 'Italian';

  @override
  String get spellLanguageMissing => 'not on this device';

  @override
  String get shortcutLinkPreview =>
      'Preview a link at once (hold while pointing)';

  @override
  String get syncMenu => 'Devices and sync…';

  @override
  String get syncTitle => 'Devices and sync';

  @override
  String get syncIntro =>
      'Your devices keep the same notes, over the local network, with no server and no account. Open this page on the other device too: both must be on the same network.';

  @override
  String get syncThisDevice => 'This device';

  @override
  String get syncPairedDevices => 'Paired devices';

  @override
  String get syncNoPaired => 'No device paired yet.';

  @override
  String get syncNearby => 'Devices nearby';

  @override
  String get syncLooking => 'Looking for devices on this network…';

  @override
  String get syncPair => 'Pair';

  @override
  String get syncNow => 'Sync now';

  @override
  String syncLast(String time) {
    return 'Last sync: $time';
  }

  @override
  String get syncNever => 'Never synced';

  @override
  String get syncRunning => 'Syncing…';

  @override
  String get syncOnNetwork => 'On this network';

  @override
  String get syncOffNetwork => 'Not on this network';

  @override
  String get syncForget => 'Forget this device';

  @override
  String syncForgetConfirm(String name) {
    return 'Forget $name? The two devices stop syncing until you pair them again.';
  }

  @override
  String syncPairTitle(String name) {
    return 'Pair with $name';
  }

  @override
  String get syncPairCheck =>
      'Check that the other device shows the same code, then confirm on both.';

  @override
  String get syncCodesMatch => 'The codes match';

  @override
  String get syncPairWaiting => 'Waiting for the other device…';

  @override
  String syncPairDone(String name) {
    return 'Paired with $name';
  }

  @override
  String get syncPairFailed => 'Pairing did not complete.';

  @override
  String get syncCannotStart => 'The sync could not start';

  @override
  String get syncNoAvahi =>
      'Cephal finds your other devices through Avahi, a service of Linux that is missing or stopped on this computer. To install it, type this in a terminal, then try again:';

  @override
  String get syncRetry => 'Try again';

  @override
  String get syncDeniedTitle => 'Cephal may not use the local network';

  @override
  String get syncDeniedIos =>
      'Without it, this device finds no other, and none finds it. Allow “Local Network” in Cephal\'s settings, then come back here.';

  @override
  String get syncDeniedMac =>
      'Without it, this Mac finds no other device, and none finds it. Allow Cephal in System Settings › Privacy & Security › Local Network.';

  @override
  String get syncOpenSettings => 'Open the settings';

  @override
  String get syncHelpTitle => 'Nothing found yet?';

  @override
  String get syncHelpPage =>
      'Open this same page in Cephal on the other device, and keep both open.';

  @override
  String get syncHelpNetwork =>
      'Put both on the same Wi-Fi or network. A guest network often keeps devices from seeing each other.';

  @override
  String get syncHelpVpn => 'Turn off the VPN, if one of them uses one.';

  @override
  String get syncHelpThisIphone =>
      'Check that “Local Network” is on in Cephal\'s settings.';

  @override
  String get syncHelpOtherIphone =>
      'On an iPhone or iPad: Settings › Privacy & Security › Local Network, turn on Cephal.';

  @override
  String get syncHelpFirewall =>
      'If this computer has a firewall, let Cephal through.';

  @override
  String get syncRecovered => 'Recovered blocks';

  @override
  String get attachmentWaitingForSync => 'Waiting for sync';

  @override
  String get lockTitle => 'Cephal is locked';

  @override
  String get lockEnterCode => 'Enter your code';

  @override
  String get lockUnlock => 'Unlock';

  @override
  String get lockWrongCode => 'Wrong code';

  @override
  String lockWait(String time) {
    return 'Too many wrong codes. Try again in $time.';
  }

  @override
  String get lockUseBiometrics => 'Use biometrics';

  @override
  String get lockBiometricReason => 'Unlock Cephal';

  @override
  String get lockForgot => 'Forgot the code?';

  @override
  String get lockForgotTitle => 'Forgotten code';

  @override
  String get lockForgotBody =>
      'The code cannot be recovered. Restoring a backup opens the app again: it replaces every note of this device with the notes of the backup, and removes the lock.';

  @override
  String get lockRestore => 'Restore a backup';

  @override
  String get lockMenu => 'App lock';

  @override
  String get lockSwitch => 'Lock with a code';

  @override
  String get lockSwitchHint =>
      'Asked when the app opens and when it comes back';

  @override
  String get lockNotice =>
      'The lock keeps others from reading your notes on this screen; it does not encrypt them on the disk. A forgotten code cannot be recovered: only restoring a backup opens the app again, so keep a recent one.';

  @override
  String get lockChooseCode => 'Choose a code';

  @override
  String lockCodeHint(int min, int max) {
    return '$min to $max digits';
  }

  @override
  String get lockCodeAgain => 'Type it again';

  @override
  String get lockCodesDiffer => 'The two codes differ';

  @override
  String lockCodeInvalid(int min, int max) {
    return 'Use $min to $max digits';
  }

  @override
  String get lockCurrentCode => 'Current code';

  @override
  String get lockChangeCode => 'Change the code';

  @override
  String get lockDelayTitle => 'Lock again after the app is left';

  @override
  String get lockDelayImmediately => 'Immediately';

  @override
  String get lockDelayOneMinute => '1 minute';

  @override
  String get lockDelayFiveMinutes => '5 minutes';

  @override
  String get lockBiometrics => 'Unlock with biometrics';

  @override
  String get lockBiometricsUnavailable => 'No biometrics on this device';

  @override
  String get lockEnabled => 'App lock on';

  @override
  String get lockDisabled => 'App lock off';

  @override
  String get lockCodeChanged => 'Code changed';

  @override
  String get lockNext => 'Next';

  @override
  String get syncStatusTitle => 'Sync';

  @override
  String get syncStatusRunning => 'Syncing…';

  @override
  String syncStatusError(String devices) {
    return 'Sync failed with $devices';
  }

  @override
  String get syncStatusCannotStart => 'Sync could not start';

  @override
  String get syncStatusNever => 'Not synced yet';

  @override
  String get syncStatusJustNow => 'Synced just now';

  @override
  String syncStatusMinutes(int n) {
    return 'Synced $n min ago';
  }

  @override
  String syncStatusHours(int n) {
    return 'Synced $n h ago';
  }

  @override
  String syncStatusOn(String date) {
    return 'Synced on $date';
  }

  @override
  String get syncRenameThis => 'Rename this device';

  @override
  String get syncRenameThisHint =>
      'The name shown on the devices you pair from now on.';

  @override
  String get syncRenamePeer => 'Rename';

  @override
  String get syncRenamePeerHint =>
      'Only on this device: the other one keeps its own name.';

  @override
  String get syncNameLabel => 'Name';

  @override
  String syncNameDefault(String name) {
    return 'Leave empty for the computer\'s name ($name)';
  }

  @override
  String get openBeside => 'Open beside';

  @override
  String get closePane => 'Close this pane';

  @override
  String get captureMenu => 'Global capture';

  @override
  String get captureIntro =>
      'Shortcuts that work from any app, even when Cephal is behind other windows or minimised.';

  @override
  String get captureShortcut => 'New note';

  @override
  String get captureChange => 'Change';

  @override
  String get captureReset => 'Default';

  @override
  String get captureReady => 'Works from any app';

  @override
  String get captureRegistering => 'Waiting for the system…';

  @override
  String get captureFailed =>
      'The system refused this shortcut: another app may already use it, or this desktop has no global shortcuts (on Wayland they need the GlobalShortcuts portal). Try another one.';

  @override
  String get captureCommandHint =>
      'You can make the shortcut in the system settings instead. On GNOME: Settings › Keyboard › View and Customize Shortcuts › Custom Shortcuts, add one with this command. It opens a new Inbox note, starting Cephal if needed.';

  @override
  String get captureCommandCopy => 'Copy the command';

  @override
  String get captureCommandCopied => 'Command copied';

  @override
  String get captureRecordTitle => 'New shortcut';

  @override
  String get captureRecordHint =>
      'Press the new shortcut: a key with Ctrl, Alt or Super (Cmd on macOS). Esc cancels.';

  @override
  String get captureTray => 'Keep Cephal in the tray';

  @override
  String get captureTrayHint =>
      'When its window is closed, Cephal keeps running: the shortcut and task reminders still work. Quit from the tray icon\'s menu.';

  @override
  String get captureTrayOpen => 'Open Cephal';

  @override
  String get captureTrayQuit => 'Quit Cephal';

  @override
  String get captureTrayVoiceNote => 'Voice note';

  @override
  String get captureTrayStopVoiceNote => 'Stop the voice note';

  @override
  String get captureTraySavingVoiceNote => 'Saving the voice note…';

  @override
  String get captureVoiceShortcut => 'Voice note';

  @override
  String get captureVoiceHint =>
      'Starts a voice note from any app, in a small window that shows the time and your voice. Press it again, or Enter, to stop and save; Esc cancels.';

  @override
  String get captureVoiceCommandHint =>
      'You can make this shortcut in the system settings instead. On GNOME: Settings › Keyboard › View and Customize Shortcuts › Custom Shortcuts, add one with this command. It starts a voice note, or stops the one going on and saves it.';

  @override
  String get recorderRecording => 'Recording';

  @override
  String get recorderStop => 'Stop and save';

  @override
  String get recorderKeys => 'Enter: stop and save · Esc: cancel';

  @override
  String get recorderSaved => 'Saved in the Inbox';

  @override
  String get recorderOpen => 'Open the note';

  @override
  String get recorderDoneKeys => 'Enter: open the note · Esc: close';

  @override
  String get recorderCloseKey => 'Esc: close';

  @override
  String get shortcutGlobalCapture => 'New note from any app';

  @override
  String get shortcutGlobalVoiceNote => 'Voice note from any app';

  @override
  String get addFile => 'Add file';

  @override
  String get slashFile => 'File';

  @override
  String get slashFileHint => 'Attach any file';

  @override
  String get slashVoice => 'Voice recording';

  @override
  String get slashVoiceHint => 'Record and write out here';

  @override
  String get decimalSeparator => '.';

  @override
  String sizeBytes(int count) {
    return '$count B';
  }

  @override
  String sizeKilobytes(String size) {
    return '$size KB';
  }

  @override
  String sizeMegabytes(String size) {
    return '$size MB';
  }

  @override
  String sizeGigabytes(String size) {
    return '$size GB';
  }

  @override
  String get fileOpen => 'Open';

  @override
  String get fileOpenFailed => 'No app could open this file';

  @override
  String get fileSaveCopy => 'Save a copy';

  @override
  String fileSaved(String name) {
    return '$name saved';
  }

  @override
  String get fileSaveFailed => 'The copy could not be saved';

  @override
  String get fileLargeTitle => 'Add a large file?';

  @override
  String fileLargeBody(String name, String size) {
    return '$name is $size. It will be copied into Cephal, into its backups and onto every synced device.';
  }

  @override
  String get fileLargeAdd => 'Add';

  @override
  String get fileDropHere => 'Drop to attach to this note';

  @override
  String get attachmentMissing => 'File not found';

  @override
  String get blockIndent => 'Indent';

  @override
  String get blockOutdent => 'Outdent';

  @override
  String get shortcutIndent =>
      'Nest the block under the one above, or take it out';

  @override
  String get blockFold => 'Fold';

  @override
  String get blockUnfold => 'Unfold';

  @override
  String get shortcutFold => 'Fold or unfold the block';

  @override
  String get keySwipeRight => 'Swipe →';

  @override
  String get shortcutParentFolder =>
      'Up to the parent folder (home list: one finger, or two on the trackpad)';

  @override
  String get syncErrorUnreachable =>
      'Does not answer: open Cephal on that device, on the same Wi-Fi network';

  @override
  String get syncErrorTimeout => 'Did not answer in time: try again';

  @override
  String get syncErrorUnpaired =>
      'No longer knows this device: forget it, then pair them again';

  @override
  String get syncErrorInterrupted =>
      'The connection broke during sync: it will start again on its own';

  @override
  String get syncErrorOther => 'Sync failed';

  @override
  String get syncErrorDetail => 'details';

  @override
  String get syncErrorClose => 'Close';

  @override
  String get syncErrorCopy => 'Copy';

  @override
  String get syncUpdateNeeded =>
      'This device and this one run different versions of Cephal: update both to sync';

  @override
  String get voiceNote => 'Voice note';

  @override
  String voiceNoteTitle(String when) {
    return 'Voice note $when';
  }

  @override
  String get voiceStop => 'Stop';

  @override
  String get voiceClose => 'Close';

  @override
  String get voiceNoMicrophone =>
      'Cephal may not use the microphone. Allow it in the system settings.';

  @override
  String get voiceRecordingFailed => 'The recording could not start.';

  @override
  String get voiceRecordingBroken => 'The recording failed: nothing was kept.';

  @override
  String get voiceSaveFailed => 'The voice note could not be saved.';

  @override
  String voiceDownloadAsk(String mb) {
    return 'To write out what you said, Cephal needs a speech model of $mb MB, downloaded once from huggingface.co. The recording and its text stay on this device.';
  }

  @override
  String get voiceDownload => 'Download';

  @override
  String get voiceWithoutText => 'Keep the recording only';

  @override
  String get voiceDownloading => 'Downloading the speech model…';

  @override
  String get voiceDownloadFailed =>
      'The download failed. Check the connection and try again.';

  @override
  String get voiceTranscribing => 'Writing out what you said…';

  @override
  String get voiceModelMenu => 'Voice notes…';

  @override
  String get voiceModelTitle => 'Voice notes';

  @override
  String get voiceModelExplain =>
      'The text of a voice note is written out on this device by a speech model. It is downloaded once from huggingface.co; the recordings and their text never leave the device.';

  @override
  String voiceModelInstalled(String size) {
    return 'The speech model is on this device ($size MB).';
  }

  @override
  String get voiceModelMissing =>
      'The speech model is not on this device: voice notes keep the recording alone until it is downloaded.';

  @override
  String get voiceModelDownloadTitle => 'Download the speech model?';

  @override
  String voiceModelDownloadAction(String size) {
    return 'Download the model ($size MB)';
  }

  @override
  String voiceModelDownloading(int percent) {
    return 'Downloading the speech model… $percent %';
  }

  @override
  String get voiceModelDelete => 'Delete the model';

  @override
  String get voiceTranscriptionFailed =>
      'The text could not be written out. The recording is kept. Cause:';

  @override
  String get voiceRetry => 'Try again';

  @override
  String get dictationShow => 'Show the recording';

  @override
  String get dictationHide => 'Hide the recording';

  @override
  String get dictate => 'Dictate';

  @override
  String get audioPlay => 'Play';

  @override
  String get audioPause => 'Pause';

  @override
  String get audioMissing => 'The recording is missing on this device.';

  @override
  String get slashQuery => 'Query';

  @override
  String get slashQueryHint => 'A live list of notes, tasks or blocks';

  @override
  String get slashTable => 'Table';

  @override
  String get slashTableHint => 'A grid of rows and columns';

  @override
  String get tableRowAbove => 'Insert row above';

  @override
  String get tableRowBelow => 'Insert row below';

  @override
  String get tableRowUp => 'Move row up';

  @override
  String get tableRowDown => 'Move row down';

  @override
  String get tableRowDelete => 'Delete row';

  @override
  String get tableColumnLeft => 'Insert column left';

  @override
  String get tableColumnRight => 'Insert column right';

  @override
  String get tableColumnMoveLeft => 'Move column left';

  @override
  String get tableColumnMoveRight => 'Move column right';

  @override
  String get tableColumnDelete => 'Delete column';

  @override
  String get tableAlignLeft => 'Align left';

  @override
  String get tableAlignCenter => 'Center';

  @override
  String get tableAlignRight => 'Align right';

  @override
  String get tableDelete => 'Delete table';

  @override
  String get tableAddRow => 'Add a row';

  @override
  String get tableAddColumn => 'Add a column';

  @override
  String get queryHint => 'Type a query: #tag is:open due:week sort:due';

  @override
  String queryCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count results',
      one: '1 result',
      zero: 'Nothing matches',
    );
    return '$_temp0';
  }

  @override
  String queryCountOf(int shown, int total) {
    return '$shown of $total results';
  }

  @override
  String queryShowMore(int count) {
    return 'Show $count more';
  }

  @override
  String get queryFailed => 'The query could not run.';

  @override
  String get queryErrorEmpty =>
      'Type a query: words, #tags, key:value, is:task…';

  @override
  String get queryErrorUnclosedQuote => 'A quote is not closed.';

  @override
  String get queryErrorParentheses => 'The parentheses do not match.';

  @override
  String get queryErrorEmptyGroup =>
      'There is nothing between the parentheses.';

  @override
  String get queryErrorOr => 'OR needs a term on each side.';

  @override
  String queryErrorIs(String word) {
    return '$word: use is:task, is:open, is:done or is:block.';
  }

  @override
  String queryErrorDate(String word) {
    return '$word: write a date as 2026-12-24, >2026-12-01, 2026-12-01..2026-12-31 or 30d.';
  }

  @override
  String queryErrorDue(String word) {
    return '$word: use a date (2026-12-24, <2026-12-24, 2026-12-01..2026-12-31), today, week, overdue or none.';
  }

  @override
  String queryErrorComparison(String word) {
    return '$word: there is nothing to compare with.';
  }

  @override
  String queryErrorSort(String word) {
    return '$word: sort by title, created, modified or due, with -asc or -desc.';
  }

  @override
  String get queryErrorSortDue => 'sort:due sorts tasks: add is:task.';

  @override
  String queryErrorLimit(String word) {
    return '$word: the limit is a number above 0.';
  }

  @override
  String queryErrorView(String word) {
    return '$word: use view:list or view:board.';
  }

  @override
  String queryErrorGroup(String word) {
    return '$word: group by a property (group:status), group:#tag, or for tasks group:state or group:due.';
  }

  @override
  String get queryErrorBoardGroup =>
      'A board of notes needs its columns: add group:status (a property) or group:#tag.';

  @override
  String get queryErrorBoardBlocks =>
      'A board shows notes or tasks, not blocks.';

  @override
  String queryErrorGroupTasks(String word) {
    return '$word groups tasks: add is:task.';
  }

  @override
  String queryErrorShow(String word) {
    return '$word: a card shows three properties at most.';
  }

  @override
  String queryErrorOption(String word) {
    return '$word goes outside parentheses, OR and -.';
  }

  @override
  String queryErrorNegatedKind(String word) {
    return '$word cannot be excluded.';
  }

  @override
  String get queryErrorMixed => 'A query lists tasks or blocks, not both.';

  @override
  String get queryErrorBlockTerm =>
      'is:block needs a word, a phrase or a #tag to look for.';

  @override
  String addButtonTooltip(String tap, String longPress) {
    return '$tap · long press: $longPress';
  }

  @override
  String get addButtonTitle => 'Capture button';

  @override
  String get addButtonNoteHere => 'Note in the folder shown';

  @override
  String get addButtonNoteInbox => 'Note in the Inbox';

  @override
  String get addButtonTap => 'Tap';

  @override
  String get addButtonLongPress => 'Long press';

  @override
  String get addButtonLongPressMouse => 'Long press or right click';

  @override
  String get addButtonList => 'List of actions';

  @override
  String get addButtonListHint => 'Opens above the button';

  @override
  String get addButtonInList => 'In the list';

  @override
  String get addButtonInListHint =>
      'New folders, photos, voice notes, files and notes from a template go into the folder shown.';

  @override
  String get addButtonTemplate => 'Note from a template';

  @override
  String get addButtonFile => 'Choose a file';

  @override
  String get addButtonPhoto => 'Take a photo';

  @override
  String get addButtonChoosePhoto => 'Choose photos';

  @override
  String get addButtonMicrophone => 'Microphone button';

  @override
  String get addButtonMicrophoneHint =>
      'Above the capture button: a voice note in one tap, in the Inbox';

  @override
  String photoAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos added to the folder shown',
      one: 'Photo added to the folder shown',
    );
    return '$_temp0';
  }

  @override
  String photosPartly(int added, int failed) {
    return '$added added, $failed could not be';
  }

  @override
  String get photoFailed => 'The photo could not be added';

  @override
  String get photoRefused =>
      'Cephal may not use the camera. Allow it in the system settings.';

  @override
  String photoRecovered(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos added',
      one: 'Photo added',
    );
    return '$_temp0';
  }

  @override
  String get fileAdded => 'File added to the folder shown';

  @override
  String get fileAddFailed => 'The file could not be added';

  @override
  String get settingsKeywordsAddButton =>
      'add button, floating button, pencil, new note, new folder, create folder, quick note, Inbox, long press, swap, photo, camera, photo library, gallery, voice, microphone, file, template';

  @override
  String get queryHintKind => 'tasks (task, open, done) or blocks';

  @override
  String get queryHintDue => 'tasks by due date';

  @override
  String get queryHintFolder => 'a folder and its sub-folders';

  @override
  String get queryHintRoot => 'the notes in no folder';

  @override
  String get queryHelpTitle => 'Query help';

  @override
  String get queryGuideTitle => 'Query syntax';

  @override
  String get queryGuideIntro =>
      'A query lists the notes, tasks or blocks that match it, and stays up to date. Write one in a query block: type / in a note, then Query. The search bar of the home screen reads the same words, tags, properties, -, OR, parentheses, created: and modified:.';

  @override
  String get queryGuideExamplesCopy => 'Examples (tap one to copy it)';

  @override
  String get queryGuideCopied => 'Query copied';

  @override
  String get queryGuideBasics => 'Combining terms';

  @override
  String get queryGuideContent => 'What the notes hold';

  @override
  String get queryGuideTasks => 'Tasks and blocks';

  @override
  String get queryGuidePlace => 'Where';

  @override
  String get queryGuideDates => 'When';

  @override
  String get queryGuideDisplay => 'How the results are shown';

  @override
  String get queryGuideDisplayIntro =>
      'These options go at the top level of the query: not inside parentheses, not after a -.';

  @override
  String get queryGuideAnd =>
      'Notes that hold both words: terms separated by spaces must all match.';

  @override
  String get queryGuidePhrase => 'These words together, in this order.';

  @override
  String get queryGuideOr =>
      'Either one. OR, in capitals, binds tighter than a space: tea OR coffee cake reads (tea OR coffee) and cake.';

  @override
  String get queryGuideNot => 'A - before a term leaves out what matches it.';

  @override
  String get queryGuideGroup => 'Parentheses group terms.';

  @override
  String get queryGuideTag =>
      'Notes with this tag or a tag nested in it (#idea/later). A tag in the title covers the whole note; a tag in a block covers the blocks nested under it.';

  @override
  String get queryGuideProperty =>
      'Notes whose property status contains done, capitals or not.';

  @override
  String get queryGuideCompare =>
      'Numbers, dates and text compare with >, >=, <, <=, or a range a..b; * leaves an end open (10..*).';

  @override
  String get queryGuideIsTask => 'Tasks instead of notes, ticked or not.';

  @override
  String get queryGuideIsOpen => 'Tasks still to do, or done.';

  @override
  String get queryGuideDueWords =>
      'Tasks by due date: due today; from today to six days on; past their date and not done; with no date.';

  @override
  String get queryGuideDueDays =>
      'Tasks due on that day (year-month-day), before or after it, or between two days (2026-12-01..2026-12-31). A due: term lists tasks even without is:task.';

  @override
  String get queryGuideIsBlock =>
      'The matching blocks themselves rather than their notes. It needs a word, a phrase or a tag.';

  @override
  String get queryGuideIn =>
      'Notes in this folder and in its subfolders. Quotes are needed when the name has spaces.';

  @override
  String get queryGuideInRoot => 'Notes outside any folder.';

  @override
  String get queryGuideLastDays =>
      'Created, or last changed, today or in the days before: 30d is the last 30 days.';

  @override
  String get queryGuideOnDay => 'On that day (year-month-day).';

  @override
  String get queryGuideDayRange =>
      'After or before a day (>, >=, <, <=), or between two days; * leaves an end open.';

  @override
  String get queryGuideSort =>
      'The order of the list: dates newest first, titles from A to Z. Add -asc or -desc to turn it (sort:due-desc). sort:due needs tasks.';

  @override
  String get queryGuideLimit => 'At most this many results.';

  @override
  String get queryGuideView =>
      'A board: columns of cards. Dragging a card to another column changes its note (the property, the tag, the state or the date). view:list is the default.';

  @override
  String get queryGuideGroupBy =>
      'The columns of a board: one per value of a property, or one per tag nested in a tag (#project/…).';

  @override
  String get queryGuideGroupTasks =>
      'For tasks: to do and done (the default of a board of tasks), or overdue, today, this week, later and no date.';

  @override
  String get queryGuideShow =>
      'Up to three values written on each card of a board: properties, created, modified, due.';

  @override
  String get queryHelpExamples => 'Examples (tap to use)';

  @override
  String get queryExampleWeek => 'tasks to do this week';

  @override
  String get queryExampleRoot => 'the notes in no folder, latest changes first';

  @override
  String get queryExampleIdeas => 'ideas that are not archived';

  @override
  String get queryExampleEither => 'books or articles';

  @override
  String get queryExampleRecent => 'notes changed in the last 7 days';

  @override
  String get queryExampleBoard => 'a board of the projects by status';

  @override
  String get queryHintCreated => 'created on, before, after, in the last days';

  @override
  String get queryHintModified => 'changed on, before, after, in the last days';

  @override
  String get queryHintSort => 'order of the list';

  @override
  String get queryHintLimit => 'how many at most';

  @override
  String get queryHintProperty => 'property';

  @override
  String get queryHintView => 'list or board';

  @override
  String get queryHintGroup => 'the columns of a board';

  @override
  String get queryHintShow => 'what the cards of a board show';

  @override
  String get boardNoValue => 'No value';

  @override
  String get boardNoTag => 'No tag';

  @override
  String get boardToDo => 'To do';

  @override
  String get boardDone => 'Done';

  @override
  String get boardOverdue => 'Overdue';

  @override
  String get boardToday => 'Today';

  @override
  String get boardThisWeek => 'This week';

  @override
  String get boardLater => 'Later';

  @override
  String get boardNoDate => 'No date';

  @override
  String boardMoved(String column) {
    return 'Moved to $column';
  }

  @override
  String get boardMoveFailed => 'The card could not be moved.';

  @override
  String get boardUndo => 'Undo';

  @override
  String get boardUndone => 'Move undone';

  @override
  String get boardEmptyColumn => 'Drop a card here';

  @override
  String boardMore(int count) {
    return '$count more';
  }

  @override
  String get calendarTitle => 'Calendar';

  @override
  String get calendarToday => 'Today';

  @override
  String get calendarPrevious => 'Previous month';

  @override
  String get calendarNext => 'Next month';

  @override
  String get calendarPreviousWeek => 'Previous week';

  @override
  String get calendarNextWeek => 'Next week';

  @override
  String get calendarWeekView => 'Show a week';

  @override
  String get calendarMonthView => 'Show the month';

  @override
  String get calendarDailyNote => 'Daily note';

  @override
  String get calendarWriteDaily => 'Write the note of this day';

  @override
  String get calendarTasks => 'Tasks due';

  @override
  String get calendarDated => 'Dated this day';

  @override
  String get calendarCreated => 'Created';

  @override
  String get calendarModified => 'Modified';

  @override
  String get calendarNothing => 'Nothing on this day.';

  @override
  String calendarTasksDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tasks due',
      one: '1 task due',
    );
    return '$_temp0';
  }

  @override
  String get calendarShow => 'Show the calendar';

  @override
  String get calendarShowHint =>
      'Turned off, the calendar leaves the menus and the bar.';

  @override
  String get calendarDateKey => 'Property that dates a note';

  @override
  String calendarDateKeyHint(String key) {
    return 'A note with $key:2026-12-24 shows on that day.';
  }

  @override
  String get calendarDateKeyInvalid => 'One word, without spaces, colons or #.';

  @override
  String get calendarOpenDay => 'This day in the calendar';

  @override
  String get todoViewTooltip => 'Ticked tasks';

  @override
  String todoHideDone(int count) {
    return 'Hide ticked tasks ($count)';
  }

  @override
  String get todoDoneLast => 'Move ticked tasks to the bottom';

  @override
  String todoHiddenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ticked tasks hidden',
      one: '1 ticked task hidden',
    );
    return '$_temp0';
  }

  @override
  String get mediaInsertText => 'Insert the text';

  @override
  String get mediaTextNone => 'No text found in this file';

  @override
  String mediaInsertTextMany(int count) {
    return 'This text makes $count paragraphs. Insert them all in the note?';
  }

  @override
  String get settingsGeneral => 'General';

  @override
  String get settingsJournal => 'Journal and calendar';

  @override
  String get settingsWriting => 'Writing';

  @override
  String get settingsData => 'Backup and data';

  @override
  String get settingsSecurity => 'Security';

  @override
  String get settingsAbout => 'Help and about';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLightName => 'Light';

  @override
  String get themeDarkName => 'Dark';

  @override
  String get settingsSearchHint => 'Search the settings';

  @override
  String get settingsNoMatch => 'No setting matches';

  @override
  String get settingsOn => 'On';

  @override
  String get settingsOff => 'Off';

  @override
  String get settingsLockOn => 'Locked by a code';

  @override
  String get settingsLockOff => 'No lock';

  @override
  String settingsDevices(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count devices paired',
      one: '1 device paired',
      zero: 'No device paired',
    );
    return '$_temp0';
  }

  @override
  String get settingsLicence => 'Licence: AGPL-3.0-or-later';

  @override
  String get settingsNotices => 'Open source licences';

  @override
  String get settingsPrivacy => 'Privacy policy';

  @override
  String get settingsSource => 'Source code';

  @override
  String get settingsVersion => 'Version';

  @override
  String get settingsVersionUnknown => 'Unknown';

  @override
  String get settingsKeywordsGeneral =>
      'language, theme, dark, light, appearance, colours, night mode';

  @override
  String get settingsKeywordsJournal =>
      'daily note, journal, date, title format, template, calendar, week';

  @override
  String get settingsKeywordsWriting =>
      'spell check, spelling, dictionary, mistakes';

  @override
  String get settingsKeywordsSemantic =>
      'semantic search, meaning, AI, model, related notes, embeddings';

  @override
  String get settingsKeywordsVoice =>
      'voice, dictation, transcription, microphone, speech model, transcribepsy';

  @override
  String get settingsKeywordsSync => 'sync, devices, pairing, phone, computer';

  @override
  String get settingsKeywordsData =>
      'backup, restore, export, import, Markdown, archive, web page, link, capture, clipper';

  @override
  String get settingsKeywordsSecurity =>
      'lock, code, password, biometrics, fingerprint, privacy';

  @override
  String get settingsKeywordsCapture =>
      'global shortcut, hotkey, tray, capture';

  @override
  String get settingsKeywordsAbout =>
      'help, query syntax, query, keyboard shortcuts, licence, privacy, source, about, version, release, build';

  @override
  String get tabNotes => 'Notes';

  @override
  String get tabToday => 'Today';

  @override
  String get settingsWaiting => 'Something in the settings waits for you';

  @override
  String whatsNewTitle(String version) {
    return 'What\'s new in Cephal $version';
  }

  @override
  String get whatsNewClose => 'Got it';

  @override
  String get whatsNewMenu => 'What\'s new, version by version';

  @override
  String get whatsNewHistory => 'Every version';

  @override
  String get whatsNewInstalled => 'installed';

  @override
  String get webCaptureReading => 'Reading the page…';

  @override
  String webCaptureFailed(String reason) {
    return 'The page could not be read: $reason';
  }

  @override
  String webCaptureKeptAsLink(String reason) {
    return 'The page could not be read ($reason): kept as a link';
  }

  @override
  String get webCaptureNoAnswer => 'the site did not answer';

  @override
  String webCaptureRefused(String code) {
    return 'the site refused (error $code)';
  }

  @override
  String get webCaptureNotPage => 'it is not a web page';

  @override
  String get webCaptureTooBig => 'it is too big';

  @override
  String get webCaptureSetting => 'Keep the text of shared pages';

  @override
  String get webCaptureSettingHint =>
      'A link shared from another app becomes a note with the page\'s text, readable offline. Off, it stays a link.';

  @override
  String get derivedTranscript => 'Transcript';

  @override
  String get derivedPageText => 'Page text';

  @override
  String get derivedImageText => 'Image text';

  @override
  String get transcribe => 'Transcribe';

  @override
  String get transcribeWaiting => 'Waiting for its turn…';

  @override
  String get transcribeNothingHeard => 'Nothing was heard in this recording.';

  @override
  String get pageTextAdd => 'Add the page text';

  @override
  String get imageTextAdd => 'Add the image text';

  @override
  String get takeOutOfNote => 'Take out of the note';

  @override
  String get takeOutOfNoteDone => 'Taken out of the note, into its folder';

  @override
  String get newerNoteTitle => 'Made with a newer version of Cephal';

  @override
  String get newerNoteBody =>
      'This note holds something this version of Cephal cannot show. Update Cephal on this device to edit it. Meanwhile you can read it, and nothing in it is lost.';

  @override
  String get newerBlock =>
      'Made with a newer version of Cephal: update the app to see it';

  @override
  String get newerItem => 'Item from a newer version of Cephal';

  @override
  String get newerItemOpen => 'Update Cephal on this device to open it';

  @override
  String get syncNewerVersion =>
      'Another device runs a newer version of Cephal. Sync goes on; update this device to see and edit everything.';

  @override
  String get propertyKeyReserved =>
      'Names starting with _ are kept for the app';

  @override
  String get vaultTitle => 'Vault';

  @override
  String get vaultIntroTitle => 'A vault for your passwords';

  @override
  String get vaultIntroBody =>
      'Passwords and secrets, encrypted, on your devices only.';

  @override
  String get vaultIntroOpen =>
      'It opens with Face ID, your fingerprint or your phone\'s code.';

  @override
  String get vaultIntroOpenCode => 'It opens with a code you choose.';

  @override
  String get vaultIntroSync =>
      'Your paired devices can have it too, once you allow each of them.';

  @override
  String get vaultIntroSheet =>
      'A recovery sheet to print opens it if you lose everything.';

  @override
  String get vaultBeta =>
      'New in this version: keep a copy of your important passwords elsewhere for now.';

  @override
  String get vaultCreate => 'Create the vault';

  @override
  String vaultOutdated(String devices) {
    return 'Update Cephal first on: $devices. Then sync them with this device.';
  }

  @override
  String get vaultNoKeyring =>
      'This computer has no open keyring, the place where the system keeps secrets. Cephal does not put the key of the vault anywhere else. Open or install one (GNOME Keyring, KWallet), then try again.';

  @override
  String get vaultReason => 'Open the vault of Cephal';

  @override
  String get vaultCodeTitle => 'Choose a code';

  @override
  String get vaultCodeHint =>
      'At least 6 characters: digits, or a word. It opens the vault on this device only.';

  @override
  String get vaultCode => 'Code';

  @override
  String get vaultCodeAgain => 'The same code again';

  @override
  String get vaultCodeShort => 'At least 6 characters';

  @override
  String get vaultCodeDiffers => 'The two codes are not the same';

  @override
  String get vaultContinue => 'Continue';

  @override
  String get vaultSheetTitle => 'Your recovery sheet';

  @override
  String get vaultSheetBody =>
      'If you lose all your devices, this key opens the vault from a backup. Nobody can give you another. Print it or copy it by hand, and put it away.';

  @override
  String get vaultSheetSave => 'Save the sheet to print it (PDF)';

  @override
  String get vaultSheetSaved => 'Sheet saved. Once printed, delete the file.';

  @override
  String get vaultSheetSaveFailed => 'The sheet could not be saved';

  @override
  String get vaultSheetFile => 'Cephal recovery sheet.pdf';

  @override
  String get vaultSheetDone => 'I have it';

  @override
  String get vaultSheetLater => 'Later';

  @override
  String get vaultSheetCheckTitle => 'Check your sheet';

  @override
  String vaultSheetCheck(int number) {
    return 'Type group $number of the key.';
  }

  @override
  String get vaultSheetCheckWrong => 'That is not what the sheet says';

  @override
  String get vaultSheetCheckBack => 'See the key again';

  @override
  String get vaultSheetReady => 'Your vault is ready';

  @override
  String get vaultSheetMissing =>
      'You have not put a recovery sheet away yet. Without it, losing your devices is losing your passwords.';

  @override
  String get vaultSheetMake => 'Make the sheet';

  @override
  String get vaultSheetNew => 'New recovery sheet';

  @override
  String get vaultSheetNewHint => 'The one before no longer opens the vault';

  @override
  String get vaultSheetNewConfirm =>
      'Make a new sheet? The one before will no longer open the vault. A backup made until now still opens with it.';

  @override
  String get vaultPdfTitle => 'Recovery sheet - Cephal vault';

  @override
  String get vaultPdfBody =>
      'This key opens the vault of Cephal if every device that has it is lost. Keep it in a safe place, away from your devices.';

  @override
  String get vaultPdfHow =>
      'To use it: install Cephal, restore a backup or pair a device, open the vault, choose \"I have the recovery sheet\", then type the key or take a photo of this sheet. Capitals, spaces and dashes do not matter.';

  @override
  String get vaultPdfAlone =>
      'The key alone is not enough: a device or a backup is needed too. But whoever has both can read everything.';

  @override
  String vaultPdfDate(String date) {
    return 'Made on $date.';
  }

  @override
  String get vaultAwayTitle => 'Your vault is on another device';

  @override
  String get vaultAwayBody =>
      'Ask for access: you allow it on a device where the vault is open.';

  @override
  String get vaultAsk => 'Ask for access';

  @override
  String get vaultAskedTitle => 'Waiting for your other device';

  @override
  String get vaultAskedBody =>
      'Open the vault there, both devices on the same network, and tap “Allow”.';

  @override
  String get vaultGivenTitle => 'Access allowed';

  @override
  String get vaultGivenBody => 'Your other device let this one in.';

  @override
  String get vaultAccept => 'Open on this device';

  @override
  String get vaultHaveSheet => 'I have the recovery sheet';

  @override
  String get vaultSheetEnter => 'Type the key of the sheet';

  @override
  String get vaultLockedTitle => 'The vault is locked';

  @override
  String get vaultUnlock => 'Open';

  @override
  String get vaultLock => 'Lock';

  @override
  String get vaultWrongCode => 'Wrong code';

  @override
  String vaultWait(String time) {
    return 'Too many wrong codes. Try again in $time.';
  }

  @override
  String get vaultWrongSheet => 'This key does not open this vault';

  @override
  String get vaultBadSheet => 'A letter is wrong or missing';

  @override
  String get vaultKeyLost =>
      'This device no longer has the key of the vault. Ask another device for access, or use the recovery sheet.';

  @override
  String get vaultDamaged => 'The vault cannot be read';

  @override
  String get vaultNewer =>
      'This vault was made by a newer version of Cephal: update this device.';

  @override
  String get vaultFailed => 'It did not work';

  @override
  String vaultRequest(String name) {
    return '$name asks to open the vault';
  }

  @override
  String get vaultRequestHint =>
      'Allow it only if you have it at hand and just asked.';

  @override
  String get vaultAllow => 'Allow';

  @override
  String get vaultRefuse => 'Refuse';

  @override
  String vaultAllowed(String name) {
    return '$name can open the vault at the next sync';
  }

  @override
  String get vaultOnlyHere => 'This vault is only on this device.';

  @override
  String vaultUnreadable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versions of items cannot be read',
      one: '1 version of an item cannot be read',
    );
    return '$_temp0';
  }

  @override
  String get vaultSearch => 'Search in the vault…';

  @override
  String get vaultEmpty => 'Nothing in the vault yet';

  @override
  String get vaultEmptyHint =>
      'Add your first password with the button at the bottom right.';

  @override
  String get vaultNoResult => 'Nothing found';

  @override
  String get vaultAdd => 'Add';

  @override
  String get vaultLogin => 'Password';

  @override
  String get vaultLoginHint => 'A site or an app: name, user, password';

  @override
  String get vaultNote => 'Secure note';

  @override
  String get vaultNoteHint => 'A code, a licence key, anything secret';

  @override
  String get vaultFieldName => 'Name';

  @override
  String get vaultFieldNameMissing => 'Give it a name';

  @override
  String get vaultFieldNameHint => 'Example: the electricity company';

  @override
  String get vaultFieldUser => 'User name or e-mail';

  @override
  String get vaultFieldPassword => 'Password';

  @override
  String get vaultFieldSite => 'Site';

  @override
  String get vaultFieldTotp => 'One-time code secret';

  @override
  String get vaultFieldTotpHint =>
      'The letters the site shows under its QR code';

  @override
  String get vaultFieldTotpBad => 'This is not such a secret';

  @override
  String get vaultFieldNote => 'Note';

  @override
  String get vaultFieldSecret => 'Secret text';

  @override
  String get vaultTotp => 'One-time code';

  @override
  String vaultTotpLeft(int seconds) {
    return '$seconds s left';
  }

  @override
  String get vaultCopy => 'Copy';

  @override
  String get vaultCopied => 'Copied';

  @override
  String get vaultCopiedSecret => 'Copied, for 30 seconds';

  @override
  String get vaultShow => 'Show';

  @override
  String get vaultHide => 'Hide';

  @override
  String get vaultOpenSite => 'Open';

  @override
  String get vaultCopyPassword => 'Copy the password';

  @override
  String get vaultEdit => 'Edit';

  @override
  String get vaultSave => 'Save';

  @override
  String get vaultDelete => 'Put in the vault\'s trash';

  @override
  String get vaultDeleted => 'In the vault\'s trash for 30 days';

  @override
  String get vaultRestore => 'Restore';

  @override
  String get vaultTrash => 'Vault\'s trash';

  @override
  String get vaultTrashEmpty => 'The vault\'s trash is empty';

  @override
  String get vaultTrashHint =>
      'Items are erased 30 days after they were deleted.';

  @override
  String get vaultHistory => 'Older passwords';

  @override
  String vaultSince(String date) {
    return 'since $date';
  }

  @override
  String vaultOther(String device, String date) {
    return 'Another password was saved on $device on $date';
  }

  @override
  String get vaultOtherUse => 'Use it';

  @override
  String get vaultOtherKeep => 'Keep the current one';

  @override
  String get vaultGenerate => 'Make a password';

  @override
  String vaultGenerateLength(int count) {
    return '$count characters';
  }

  @override
  String get vaultGenerateSymbols => 'With symbols';

  @override
  String get vaultGenerateAnother => 'Another one';

  @override
  String get vaultGenerateUse => 'Use this one';

  @override
  String get vaultLeave => 'Leave without saving?';

  @override
  String get vaultLeaveYes => 'Leave';

  @override
  String get vaultSettings => 'Vault settings';

  @override
  String get vaultChangeCode => 'Change the code of this device';

  @override
  String get vaultUseDevice => 'Open with Face ID or the fingerprint';

  @override
  String get vaultWayDevice =>
      'This device opens the vault with Face ID, the fingerprint or its own code.';

  @override
  String get vaultWayCode => 'This device opens the vault with a code.';

  @override
  String get vaultChanged => 'Done';

  @override
  String get vaultTwo =>
      'There are two vaults: this one, and an older one made on another device.';

  @override
  String get vaultTwoHint =>
      'If you made both, join them to have everything in one place.';

  @override
  String get vaultJoin => 'Join the vaults';

  @override
  String get vaultJoinAsked =>
      'To join the two vaults, open the vault on the other device and tap \"Allow\".';

  @override
  String get vaultJoinGiven =>
      'The other device agreed: the two vaults can be joined.';

  @override
  String get vaultOtherApart =>
      'Another vault was made on another device. Open it there: it will offer to join them.';

  @override
  String get vaultJoinedTitle => 'Your vaults are joined';

  @override
  String get vaultJoinedBody =>
      'The recovery sheet made on this device no longer opens everything. Keep the other device\'s, or make a new one.';

  @override
  String get vaultJoinedKeep => 'I have the other one';

  @override
  String get vaultSheetPhoto => 'Take a photo of the sheet';

  @override
  String get vaultSheetPhotoUnread =>
      'The key could not be read. Take the photo closer, or type it.';

  @override
  String get vaultSheetPhotoCheck =>
      'Check the letters read: one of them is wrong';

  @override
  String get vaultAutoLockHour => 'After 1 hour';

  @override
  String get vaultAutoLock => 'Lock when not used';

  @override
  String vaultAutoLockAfter(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'After $minutes minutes',
      one: 'After 1 minute',
    );
    return '$_temp0';
  }

  @override
  String vaultSearchFor(String query) {
    return 'Search \"$query\" in the vault';
  }

  @override
  String get slashSecret => 'Secret';

  @override
  String get slashSecretHint => 'A password or a code, kept in the vault';

  @override
  String get secretPick => 'Choose in the vault';

  @override
  String get secretNew => 'New secret';

  @override
  String get secretCard => 'Secret in the vault';

  @override
  String get secretGone => 'This secret is no longer in the vault';

  @override
  String get secretOpen => 'Details';

  @override
  String get secretRemoved =>
      'Taken out of the note. The secret stays in the vault.';

  @override
  String get imageResize => 'Drag to resize';

  @override
  String get imageSize => 'Size of the image';

  @override
  String get imageSmall => 'Small';

  @override
  String get imageMedium => 'Medium';

  @override
  String get imageLarge => 'Large';

  @override
  String get imageFull => 'Full width';

  @override
  String get vaultFillTitle => 'Fill with Cephal';

  @override
  String get vaultFillSaveTitle => 'Save in the vault';

  @override
  String vaultFillSaveFor(String place) {
    return 'Password typed for $place';
  }

  @override
  String vaultFillFor(String place) {
    return 'For $place';
  }

  @override
  String vaultFillNothing(String place) {
    return 'Nothing in the vault for $place';
  }

  @override
  String get vaultFillOthers => 'Other passwords';

  @override
  String vaultFillLocked(String place) {
    return 'Open it to fill $place.';
  }

  @override
  String vaultFillLockedSave(String place) {
    return 'Open it to save the password typed for $place.';
  }

  @override
  String get vaultFillKnown => 'Already in the vault';

  @override
  String vaultFillSaved(String name) {
    return '$name is in the vault';
  }

  @override
  String vaultFillUpdated(String name) {
    return '$name is up to date in the vault';
  }

  @override
  String vaultFillChange(String name) {
    return 'Update “$name”';
  }

  @override
  String get vaultFillNew => 'Keep as a new one';

  @override
  String get vaultFillChangeHint =>
      'The one before stays in its “Older passwords”.';

  @override
  String get vaultFillUpdateButton => 'Update';

  @override
  String get vaultFillOpenApp => 'Open Cephal';

  @override
  String get vaultFillNone =>
      'There is no vault on this device yet. Make it in Cephal.';

  @override
  String get vaultFillAway =>
      'This device cannot open the vault yet. Ask for access in Cephal.';

  @override
  String get vaultFillUpdate =>
      'Open Cephal once to finish its update, then try again.';

  @override
  String vaultFillOtherTitle(String name, String place) {
    return 'Fill “$name” on $place?';
  }

  @override
  String get vaultFillOtherNone =>
      'This password is not linked to any site or app yet.';

  @override
  String vaultFillOtherSite(String places, String place) {
    return 'This password is for $places, and the page is $place. A fake site can look like the real one: if this surprises you, do not fill it.';
  }

  @override
  String vaultFillOtherApp(String places, String place) {
    return 'This password is for $places, and $place asks for it. If this surprises you, do not fill it.';
  }

  @override
  String get vaultFillOnce => 'Fill this time';

  @override
  String get vaultFillAlways => 'Fill and remember';

  @override
  String vaultFillDoubtBrowser(String app, String place) {
    return '$app says this page is $place, which Cephal cannot check.';
  }

  @override
  String vaultFillDoubtFrame(String page, String place) {
    return 'The page is $page, but it is $place that asks for the password.';
  }

  @override
  String get vaultFillDoubtApp => 'Cephal cannot check which app this is.';

  @override
  String get vaultFieldApp => 'App';

  @override
  String get vaultFillSetting => 'Fill and save passwords';

  @override
  String get vaultFillSettingOn => 'On, in apps and sites';

  @override
  String get vaultFillSettingOff => 'In apps and sites, on this phone';

  @override
  String get vaultFillIntroTitle => 'Passwords without copying';

  @override
  String get vaultFillIntro =>
      'When you sign in, Cephal offers to save the password you typed, then fills it the next time. It stays on your devices.';

  @override
  String get vaultFillStepPhone => 'Choose Cephal on this phone';

  @override
  String get vaultFillStepPhoneHint =>
      'Cephal then replaces the service in use, such as Google\'s or Samsung Pass.';

  @override
  String get vaultFillStepChrome => 'Allow it in Chrome';

  @override
  String get vaultFillStepChromeHint =>
      'In the page that opens, choose “Autofill using another service”. Chrome then stops offering to save passwords itself.';

  @override
  String get vaultFillStepDo => 'Set up';

  @override
  String get vaultFillStepDone => 'Done';

  @override
  String get vaultFillReady => 'Ready. Sign in somewhere to try it.';

  @override
  String get vaultFillTurnOff => 'Stop using Cephal';

  @override
  String get vaultAppForget => 'Unlink';

  @override
  String get vaultFillOfferNo => 'Not now';

  @override
  String get vaultFillPageTitle => 'Autofill';

  @override
  String get selectionStyle => 'Style';

  @override
  String get styleBold => 'Bold';

  @override
  String get styleItalic => 'Italic';

  @override
  String get styleStrike => 'Strike';

  @override
  String get styleHighlight => 'Highlight';

  @override
  String get styleCode => 'Code';
}

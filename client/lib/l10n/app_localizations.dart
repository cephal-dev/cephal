// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_fr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('fr'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Cephal'**
  String get appTitle;

  /// No description provided for @notes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get notes;

  /// No description provided for @untitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get untitled;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @renameFile.
  ///
  /// In en, this message translates to:
  /// **'Rename the file'**
  String get renameFile;

  /// No description provided for @link.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get link;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @tags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get tags;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search…'**
  String get search;

  /// No description provided for @removeTagFilter.
  ///
  /// In en, this message translates to:
  /// **'Remove #{tag}'**
  String removeTagFilter(String tag);

  /// No description provided for @noResultsFor.
  ///
  /// In en, this message translates to:
  /// **'No results for \"{query}\"'**
  String noResultsFor(String query);

  /// No description provided for @createFolder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get createFolder;

  /// No description provided for @enterFolderName.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get enterFolderName;

  /// No description provided for @failedToCreateFolder.
  ///
  /// In en, this message translates to:
  /// **'Failed to create folder: {error}'**
  String failedToCreateFolder(String error);

  /// No description provided for @toggleTheme.
  ///
  /// In en, this message translates to:
  /// **'Toggle theme'**
  String get toggleTheme;

  /// No description provided for @toggleView.
  ///
  /// In en, this message translates to:
  /// **'Toggle view'**
  String get toggleView;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System language'**
  String get languageSystem;

  /// No description provided for @moveTo.
  ///
  /// In en, this message translates to:
  /// **'Move to…'**
  String get moveTo;

  /// No description provided for @movedToFolder.
  ///
  /// In en, this message translates to:
  /// **'Moved to “{folder}”'**
  String movedToFolder(String folder);

  /// No description provided for @edgeZoneHint.
  ///
  /// In en, this message translates to:
  /// **'Let go to put it here, or hold to open'**
  String get edgeZoneHint;

  /// No description provided for @edgeDropHere.
  ///
  /// In en, this message translates to:
  /// **'Let go to put it in “{folder}”'**
  String edgeDropHere(String folder);

  /// No description provided for @moveToTitle.
  ///
  /// In en, this message translates to:
  /// **'Move to a folder'**
  String get moveToTitle;

  /// No description provided for @moveToFolderOrNote.
  ///
  /// In en, this message translates to:
  /// **'Move to a folder or a note'**
  String get moveToFolderOrNote;

  /// No description provided for @moveIntoNote.
  ///
  /// In en, this message translates to:
  /// **'Into a note…'**
  String get moveIntoNote;

  /// No description provided for @moveIntoNoteHint.
  ///
  /// In en, this message translates to:
  /// **'Put it in which note?'**
  String get moveIntoNoteHint;

  /// No description provided for @createNoteDrop.
  ///
  /// In en, this message translates to:
  /// **'Create a note'**
  String get createNoteDrop;

  /// No description provided for @createNoteDone.
  ///
  /// In en, this message translates to:
  /// **'Note created'**
  String get createNoteDone;

  /// No description provided for @newNote.
  ///
  /// In en, this message translates to:
  /// **'New note'**
  String get newNote;

  /// No description provided for @quickNoteInbox.
  ///
  /// In en, this message translates to:
  /// **'Quick note (Inbox)'**
  String get quickNoteInbox;

  /// No description provided for @addImage.
  ///
  /// In en, this message translates to:
  /// **'Add image'**
  String get addImage;

  /// No description provided for @addPdf.
  ///
  /// In en, this message translates to:
  /// **'Add PDF'**
  String get addPdf;

  /// No description provided for @zoomIn.
  ///
  /// In en, this message translates to:
  /// **'Zoom +'**
  String get zoomIn;

  /// No description provided for @zoomOut.
  ///
  /// In en, this message translates to:
  /// **'Zoom -'**
  String get zoomOut;

  /// No description provided for @updatedOn.
  ///
  /// In en, this message translates to:
  /// **'Updated: {date}'**
  String updatedOn(String date);

  /// No description provided for @pdfTapToOpen.
  ///
  /// In en, this message translates to:
  /// **'PDF · Tap to open'**
  String get pdfTapToOpen;

  /// No description provided for @tapToOpen.
  ///
  /// In en, this message translates to:
  /// **'Tap to open'**
  String get tapToOpen;

  /// No description provided for @imageNotFound.
  ///
  /// In en, this message translates to:
  /// **'Image not found'**
  String get imageNotFound;

  /// No description provided for @previewUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Preview unavailable'**
  String get previewUnavailable;

  /// No description provided for @backlinks.
  ///
  /// In en, this message translates to:
  /// **'Backlinks'**
  String get backlinks;

  /// No description provided for @unlinkedMentions.
  ///
  /// In en, this message translates to:
  /// **'Unlinked mentions'**
  String get unlinkedMentions;

  /// No description provided for @titleAlreadyUsed.
  ///
  /// In en, this message translates to:
  /// **'Title already used'**
  String get titleAlreadyUsed;

  /// No description provided for @titleAlreadyUsedBody.
  ///
  /// In en, this message translates to:
  /// **'A note titled \"{title}\" already exists. Note titles must be unique.'**
  String titleAlreadyUsedBody(String title);

  /// No description provided for @editTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit title'**
  String get editTitle;

  /// No description provided for @renameTo.
  ///
  /// In en, this message translates to:
  /// **'Rename to \"{title}\"'**
  String renameTo(String title);

  /// No description provided for @enterTitle.
  ///
  /// In en, this message translates to:
  /// **'Enter title here'**
  String get enterTitle;

  /// No description provided for @renameTag.
  ///
  /// In en, this message translates to:
  /// **'Rename #{tag}'**
  String renameTag(String tag);

  /// No description provided for @nestedTagsFollow.
  ///
  /// In en, this message translates to:
  /// **'Nested tags (#{tag}/...) follow'**
  String nestedTagsFollow(String tag);

  /// No description provided for @invalidTag.
  ///
  /// In en, this message translates to:
  /// **'Letters, digits, _ - and /'**
  String get invalidTag;

  /// No description provided for @deleteTagTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete #{tag}?'**
  String deleteTagTitle(String tag);

  /// No description provided for @deleteTagBody.
  ///
  /// In en, this message translates to:
  /// **'The tag is removed from {count, plural, =1{1 block} other{{count} blocks}} (nested tags included). The words stay as plain text.'**
  String deleteTagBody(int count);

  /// No description provided for @noTagsYet.
  ///
  /// In en, this message translates to:
  /// **'No tags yet. Type #idea in a note to create one.'**
  String get noTagsYet;

  /// No description provided for @nothingUsesTag.
  ///
  /// In en, this message translates to:
  /// **'Nothing uses this tag.'**
  String get nothingUsesTag;

  /// No description provided for @noteCopiedAsMarkdown.
  ///
  /// In en, this message translates to:
  /// **'Note copied as Markdown'**
  String get noteCopiedAsMarkdown;

  /// No description provided for @referencedInBlocks.
  ///
  /// In en, this message translates to:
  /// **'Referenced in {count, plural, =1{1 block} other{{count} blocks}}'**
  String referencedInBlocks(int count);

  /// No description provided for @deleteReferencedBlockTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete a referenced block?'**
  String get deleteReferencedBlockTitle;

  /// No description provided for @deleteReferencedBlockBody.
  ///
  /// In en, this message translates to:
  /// **'This block is referenced in {count, plural, =1{1 block. That reference will show \"Deleted block\".} other{{count} blocks. Those references will show \"Deleted block\".}}'**
  String deleteReferencedBlockBody(int count);

  /// No description provided for @deleteReferencedContentTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete referenced content?'**
  String get deleteReferencedContentTitle;

  /// No description provided for @deleteReferencedContentBody.
  ///
  /// In en, this message translates to:
  /// **'Blocks in this item are referenced in {count, plural, =1{1 block elsewhere. That reference will show \"Deleted block\".} other{{count} blocks elsewhere. Those references will show \"Deleted block\".}}'**
  String deleteReferencedContentBody(int count);

  /// No description provided for @noteNotFound.
  ///
  /// In en, this message translates to:
  /// **'Note not found'**
  String get noteNotFound;

  /// No description provided for @noteNotFoundBody.
  ///
  /// In en, this message translates to:
  /// **'No note is titled \"{title}\". Create it?'**
  String noteNotFoundBody(String title);

  /// No description provided for @removeReference.
  ///
  /// In en, this message translates to:
  /// **'Remove reference'**
  String get removeReference;

  /// No description provided for @reference.
  ///
  /// In en, this message translates to:
  /// **'Reference'**
  String get reference;

  /// No description provided for @thisNote.
  ///
  /// In en, this message translates to:
  /// **'This note'**
  String get thisNote;

  /// No description provided for @deletedBlock.
  ///
  /// In en, this message translates to:
  /// **'Deleted block'**
  String get deletedBlock;

  /// No description provided for @noNotesFound.
  ///
  /// In en, this message translates to:
  /// **'No notes found'**
  String get noNotesFound;

  /// No description provided for @typeToSearchBlocks.
  ///
  /// In en, this message translates to:
  /// **'Type to search blocks'**
  String get typeToSearchBlocks;

  /// No description provided for @noBlocksFound.
  ///
  /// In en, this message translates to:
  /// **'No blocks found'**
  String get noBlocksFound;

  /// No description provided for @heading1.
  ///
  /// In en, this message translates to:
  /// **'Heading 1'**
  String get heading1;

  /// No description provided for @heading2.
  ///
  /// In en, this message translates to:
  /// **'Heading 2'**
  String get heading2;

  /// No description provided for @heading3.
  ///
  /// In en, this message translates to:
  /// **'Heading 3'**
  String get heading3;

  /// No description provided for @slashText.
  ///
  /// In en, this message translates to:
  /// **'Text'**
  String get slashText;

  /// No description provided for @slashTextHint.
  ///
  /// In en, this message translates to:
  /// **'Plain paragraph'**
  String get slashTextHint;

  /// No description provided for @slashH1Hint.
  ///
  /// In en, this message translates to:
  /// **'Big section heading'**
  String get slashH1Hint;

  /// No description provided for @slashH2Hint.
  ///
  /// In en, this message translates to:
  /// **'Medium section heading'**
  String get slashH2Hint;

  /// No description provided for @slashH3Hint.
  ///
  /// In en, this message translates to:
  /// **'Small section heading'**
  String get slashH3Hint;

  /// No description provided for @slashBulleted.
  ///
  /// In en, this message translates to:
  /// **'Bulleted list'**
  String get slashBulleted;

  /// No description provided for @slashBulletedHint.
  ///
  /// In en, this message translates to:
  /// **'A list item with a bullet'**
  String get slashBulletedHint;

  /// No description provided for @slashNumbered.
  ///
  /// In en, this message translates to:
  /// **'Numbered list'**
  String get slashNumbered;

  /// No description provided for @slashNumberedHint.
  ///
  /// In en, this message translates to:
  /// **'A list item with a number'**
  String get slashNumberedHint;

  /// No description provided for @slashQuote.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get slashQuote;

  /// No description provided for @slashQuoteHint.
  ///
  /// In en, this message translates to:
  /// **'Set a passage apart'**
  String get slashQuoteHint;

  /// No description provided for @slashCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get slashCode;

  /// No description provided for @slashCodeHint.
  ///
  /// In en, this message translates to:
  /// **'Monospace block, Enter adds a line'**
  String get slashCodeHint;

  /// No description provided for @slashImage.
  ///
  /// In en, this message translates to:
  /// **'Image'**
  String get slashImage;

  /// No description provided for @slashImageHint.
  ///
  /// In en, this message translates to:
  /// **'Insert a picture from a file'**
  String get slashImageHint;

  /// No description provided for @slashPdf.
  ///
  /// In en, this message translates to:
  /// **'PDF'**
  String get slashPdf;

  /// No description provided for @slashPdfHint.
  ///
  /// In en, this message translates to:
  /// **'Insert a PDF from a file'**
  String get slashPdfHint;

  /// No description provided for @nothingToSave.
  ///
  /// In en, this message translates to:
  /// **'Nothing to save from this share'**
  String get nothingToSave;

  /// No description provided for @savedToInbox.
  ///
  /// In en, this message translates to:
  /// **'Saved {saved, plural, =1{1 item} other{{saved} items}} to {inbox}{skipped, plural, =0{} other{ ({skipped} unsupported skipped)}}'**
  String savedToInbox(int saved, String inbox, int skipped);

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to Cephal'**
  String get welcomeTitle;

  /// No description provided for @linkingTitle.
  ///
  /// In en, this message translates to:
  /// **'Linking and organising'**
  String get linkingTitle;

  /// No description provided for @gettingStarted.
  ///
  /// In en, this message translates to:
  /// **'Getting started'**
  String get gettingStarted;

  /// No description provided for @inbox.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get inbox;

  /// No description provided for @dataChoiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Which notes should Cephal open?'**
  String get dataChoiceTitle;

  /// No description provided for @dataChoiceBody.
  ///
  /// In en, this message translates to:
  /// **'Several sets of notes were found on this computer. Cephal now keeps your notes in one folder: {folder}. Nothing is deleted or overwritten: the sets you do not choose stay where they are, and notes replaced in that folder are renamed beside it (data-before-…).'**
  String dataChoiceBody(String folder);

  /// No description provided for @dataChoiceCurrent.
  ///
  /// In en, this message translates to:
  /// **'Notes in the Cephal folder'**
  String get dataChoiceCurrent;

  /// No description provided for @dataChoiceFound.
  ///
  /// In en, this message translates to:
  /// **'Notes found in another folder'**
  String get dataChoiceFound;

  /// No description provided for @dataChoiceDetails.
  ///
  /// In en, this message translates to:
  /// **'{notes, plural, =0{No note} =1{1 note} other{{notes} notes}}, {attachments, plural, =0{no attachment} =1{1 attachment} other{{attachments} attachments}}'**
  String dataChoiceDetails(int notes, int attachments);

  /// No description provided for @dataChoiceLastChange.
  ///
  /// In en, this message translates to:
  /// **'Last change: {date}'**
  String dataChoiceLastChange(String date);

  /// No description provided for @dataChoiceUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This database could not be read'**
  String get dataChoiceUnreadable;

  /// No description provided for @dataChoiceUse.
  ///
  /// In en, this message translates to:
  /// **'Use these notes'**
  String get dataChoiceUse;

  /// No description provided for @dataMoveFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your notes could not be moved'**
  String get dataMoveFailedTitle;

  /// No description provided for @dataMoveFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Cephal opens them where they are, in {folder}, and will try again at the next start.'**
  String dataMoveFailedBody(String folder);

  /// No description provided for @dataMoveFailedContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get dataMoveFailedContinue;

  /// No description provided for @backupMenu.
  ///
  /// In en, this message translates to:
  /// **'Backup, import and export'**
  String get backupMenu;

  /// No description provided for @importMarkdown.
  ///
  /// In en, this message translates to:
  /// **'Import Markdown files…'**
  String get importMarkdown;

  /// No description provided for @exportEverything.
  ///
  /// In en, this message translates to:
  /// **'Export everything as Markdown…'**
  String get exportEverything;

  /// No description provided for @exportTooltip.
  ///
  /// In en, this message translates to:
  /// **'Export as Markdown'**
  String get exportTooltip;

  /// No description provided for @exportDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Export as Markdown'**
  String get exportDialogTitle;

  /// No description provided for @exportDone.
  ///
  /// In en, this message translates to:
  /// **'{notes, plural, =0{Exported} =1{1 note exported} other{{notes} notes exported}}'**
  String exportDone(int notes);

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'The export failed'**
  String get exportFailed;

  /// No description provided for @backupCreate.
  ///
  /// In en, this message translates to:
  /// **'Back up everything…'**
  String get backupCreate;

  /// No description provided for @backupRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore a backup…'**
  String get backupRestore;

  /// No description provided for @backupSaveDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Save the backup'**
  String get backupSaveDialogTitle;

  /// No description provided for @backupDone.
  ///
  /// In en, this message translates to:
  /// **'Backup saved ({count, plural, =0{no attachment} =1{1 attachment} other{{count} attachments}})'**
  String backupDone(int count);

  /// No description provided for @backupFailed.
  ///
  /// In en, this message translates to:
  /// **'The backup failed'**
  String get backupFailed;

  /// No description provided for @restoreConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore a backup?'**
  String get restoreConfirmTitle;

  /// No description provided for @restoreConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'All your notes and attachments will be replaced by the content of the backup. This cannot be undone: back up first if you want to keep the current ones.'**
  String get restoreConfirmBody;

  /// No description provided for @restoreAction.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restoreAction;

  /// No description provided for @restoreDone.
  ///
  /// In en, this message translates to:
  /// **'Backup restored'**
  String get restoreDone;

  /// No description provided for @restoreDoneFromTree.
  ///
  /// In en, this message translates to:
  /// **'Backup restored from cephal.json (the database in the archive was unusable)'**
  String get restoreDoneFromTree;

  /// No description provided for @importDone.
  ///
  /// In en, this message translates to:
  /// **'{notes, plural, =0{Nothing imported} =1{1 note imported} other{{notes} notes imported}}{folders, plural, =0{} =1{ in 1 new folder} other{ in {folders} new folders}}{skipped, plural, =0{} =1{ (1 file that is not Markdown skipped)} other{ ({skipped} files that are not Markdown skipped)}}'**
  String importDone(int notes, int folders, int skipped);

  /// No description provided for @importFailed.
  ///
  /// In en, this message translates to:
  /// **'The import failed'**
  String get importFailed;

  /// No description provided for @restoreNotABackup.
  ///
  /// In en, this message translates to:
  /// **'This file is not a Cephal backup'**
  String get restoreNotABackup;

  /// No description provided for @restoreTooNew.
  ///
  /// In en, this message translates to:
  /// **'This backup comes from a newer version of Cephal'**
  String get restoreTooNew;

  /// No description provided for @restoreCorrupt.
  ///
  /// In en, this message translates to:
  /// **'The database in this backup is damaged'**
  String get restoreCorrupt;

  /// No description provided for @restoreFailed.
  ///
  /// In en, this message translates to:
  /// **'The restore failed, your notes were left as they were'**
  String get restoreFailed;

  /// No description provided for @refactorMenu.
  ///
  /// In en, this message translates to:
  /// **'Reorganise'**
  String get refactorMenu;

  /// No description provided for @moveBlockAction.
  ///
  /// In en, this message translates to:
  /// **'Move block to…'**
  String get moveBlockAction;

  /// No description provided for @promoteBlockAction.
  ///
  /// In en, this message translates to:
  /// **'Turn block into a note…'**
  String get promoteBlockAction;

  /// No description provided for @splitNoteAction.
  ///
  /// In en, this message translates to:
  /// **'Split note here…'**
  String get splitNoteAction;

  /// No description provided for @mergeNoteAction.
  ///
  /// In en, this message translates to:
  /// **'Merge a note into this one…'**
  String get mergeNoteAction;

  /// No description provided for @pickNoteMoveTitle.
  ///
  /// In en, this message translates to:
  /// **'Move to which note?'**
  String get pickNoteMoveTitle;

  /// No description provided for @pickNoteMergeTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge which note into this one?'**
  String get pickNoteMergeTitle;

  /// No description provided for @pickNoteEmpty.
  ///
  /// In en, this message translates to:
  /// **'No note found'**
  String get pickNoteEmpty;

  /// No description provided for @newNoteTitleLabel.
  ///
  /// In en, this message translates to:
  /// **'Title of the new note'**
  String get newNoteTitleLabel;

  /// No description provided for @promoteDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn into a note'**
  String get promoteDialogTitle;

  /// No description provided for @splitDialogTitle.
  ///
  /// In en, this message translates to:
  /// **'Split the note'**
  String get splitDialogTitle;

  /// No description provided for @refactorMoved.
  ///
  /// In en, this message translates to:
  /// **'Moved {count, plural, =1{1 block} other{{count} blocks}} to “{title}”'**
  String refactorMoved(int count, String title);

  /// No description provided for @refactorCreated.
  ///
  /// In en, this message translates to:
  /// **'Created the note “{title}” with {count, plural, =1{1 block} other{{count} blocks}}'**
  String refactorCreated(int count, String title);

  /// No description provided for @refactorMerged.
  ///
  /// In en, this message translates to:
  /// **'“{title}” merged into this note'**
  String refactorMerged(String title);

  /// No description provided for @refactorUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get refactorUndo;

  /// No description provided for @refactorUndone.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get refactorUndone;

  /// No description provided for @refactorTitleBlock.
  ///
  /// In en, this message translates to:
  /// **'The first block is the title of the note: it cannot be moved.'**
  String get refactorTitleBlock;

  /// No description provided for @refactorTitleTaken.
  ///
  /// In en, this message translates to:
  /// **'A note with this title already exists.'**
  String get refactorTitleTaken;

  /// No description provided for @refactorEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'The title cannot be empty.'**
  String get refactorEmptyTitle;

  /// No description provided for @refactorNothing.
  ///
  /// In en, this message translates to:
  /// **'There is nothing to do here.'**
  String get refactorNothing;

  /// No description provided for @refactorFailed.
  ///
  /// In en, this message translates to:
  /// **'The change failed, nothing was modified'**
  String get refactorFailed;

  /// No description provided for @mergeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Merge “{title}” here?'**
  String mergeConfirmTitle(String title);

  /// No description provided for @mergeConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'All its blocks are added at the end of this note, the links to it point here, and the note “{title}” is deleted. You can undo right after.'**
  String mergeConfirmBody(String title);

  /// No description provided for @mergeAction.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get mergeAction;

  /// No description provided for @trashTitle.
  ///
  /// In en, this message translates to:
  /// **'Trash'**
  String get trashTitle;

  /// No description provided for @trashEmpty.
  ///
  /// In en, this message translates to:
  /// **'The trash is empty'**
  String get trashEmpty;

  /// No description provided for @trashEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Deleted notes, folders, images and PDFs stay here for 30 days before they are erased.'**
  String get trashEmptyHint;

  /// No description provided for @trashRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get trashRestore;

  /// No description provided for @trashDeleteForever.
  ///
  /// In en, this message translates to:
  /// **'Delete forever'**
  String get trashDeleteForever;

  /// No description provided for @trashEmptyAction.
  ///
  /// In en, this message translates to:
  /// **'Empty the trash'**
  String get trashEmptyAction;

  /// No description provided for @trashEmptyConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Empty the trash?'**
  String get trashEmptyConfirmTitle;

  /// No description provided for @trashEmptyConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 item} other{{count} items}} will be erased for good, with the files they hold. This cannot be undone.'**
  String trashEmptyConfirmBody(int count);

  /// No description provided for @trashPurgeConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete “{title}” forever?'**
  String trashPurgeConfirmTitle(String title);

  /// No description provided for @trashPurgeConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'It cannot be restored afterwards.'**
  String get trashPurgeConfirmBody;

  /// No description provided for @trashHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get trashHome;

  /// No description provided for @trashBlockCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 block} other{{count} blocks}}'**
  String trashBlockCount(int count);

  /// No description provided for @trashDeletedOn.
  ///
  /// In en, this message translates to:
  /// **'Deleted {date}'**
  String trashDeletedOn(String date);

  /// No description provided for @trashErasedIn.
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =0{erased today} =1{erased tomorrow} other{erased in {days} days}}'**
  String trashErasedIn(int days);

  /// No description provided for @trashRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored “{title}”'**
  String trashRestored(String title);

  /// No description provided for @trashRestoredRenamed.
  ///
  /// In en, this message translates to:
  /// **'Restored as “{title}”: its title was taken'**
  String trashRestoredRenamed(String title);

  /// No description provided for @trashRestoredInNewNote.
  ///
  /// In en, this message translates to:
  /// **'Its note is gone: restored in the new note “{title}”'**
  String trashRestoredInNewNote(String title);

  /// No description provided for @movedToTrash.
  ///
  /// In en, this message translates to:
  /// **'Moved to the trash'**
  String get movedToTrash;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @trashFailed.
  ///
  /// In en, this message translates to:
  /// **'The trash could not be updated'**
  String get trashFailed;

  /// No description provided for @autoBackupMenu.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup…'**
  String get autoBackupMenu;

  /// No description provided for @autoBackupTitle.
  ///
  /// In en, this message translates to:
  /// **'Automatic backup'**
  String get autoBackupTitle;

  /// No description provided for @autoBackupSwitch.
  ///
  /// In en, this message translates to:
  /// **'Back up every day'**
  String get autoBackupSwitch;

  /// No description provided for @autoBackupSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'One backup a day when the app is open, the last few kept.'**
  String get autoBackupSwitchHint;

  /// No description provided for @autoBackupFolder.
  ///
  /// In en, this message translates to:
  /// **'Backup folder'**
  String get autoBackupFolder;

  /// No description provided for @autoBackupFolderDefault.
  ///
  /// In en, this message translates to:
  /// **'App storage (the default)'**
  String get autoBackupFolderDefault;

  /// No description provided for @autoBackupFolderChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get autoBackupFolderChoose;

  /// No description provided for @autoBackupFolderReset.
  ///
  /// In en, this message translates to:
  /// **'Use the default'**
  String get autoBackupFolderReset;

  /// No description provided for @autoBackupFolderNotWritable.
  ///
  /// In en, this message translates to:
  /// **'Cephal cannot write in this folder'**
  String get autoBackupFolderNotWritable;

  /// No description provided for @autoBackupKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep the last backups'**
  String get autoBackupKeep;

  /// No description provided for @autoBackupKeepCount.
  ///
  /// In en, this message translates to:
  /// **'{count} backups'**
  String autoBackupKeepCount(int count);

  /// No description provided for @autoBackupLast.
  ///
  /// In en, this message translates to:
  /// **'Last backup: {date}'**
  String autoBackupLast(String date);

  /// No description provided for @autoBackupNever.
  ///
  /// In en, this message translates to:
  /// **'No backup made yet'**
  String get autoBackupNever;

  /// No description provided for @autoBackupNow.
  ///
  /// In en, this message translates to:
  /// **'Back up now'**
  String get autoBackupNow;

  /// No description provided for @autoBackupRunning.
  ///
  /// In en, this message translates to:
  /// **'Backing up…'**
  String get autoBackupRunning;

  /// No description provided for @autoBackupNowDone.
  ///
  /// In en, this message translates to:
  /// **'Backup made'**
  String get autoBackupNowDone;

  /// No description provided for @autoBackupFailed.
  ///
  /// In en, this message translates to:
  /// **'The automatic backup failed'**
  String get autoBackupFailed;

  /// No description provided for @autoBackupFailedDetail.
  ///
  /// In en, this message translates to:
  /// **'The automatic backup failed: {reason}'**
  String autoBackupFailedDetail(String reason);

  /// No description provided for @autoBackupSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get autoBackupSettings;

  /// No description provided for @dismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismiss;

  /// No description provided for @autoBackupSameDevice.
  ///
  /// In en, this message translates to:
  /// **'Backups in the app\'s own storage protect against a mistake, not against losing the device. Choose another folder (a synced one, an external drive) for that.'**
  String get autoBackupSameDevice;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyTooltip.
  ///
  /// In en, this message translates to:
  /// **'Version history'**
  String get historyTooltip;

  /// No description provided for @undoTooltip.
  ///
  /// In en, this message translates to:
  /// **'Undo (Ctrl+Z)'**
  String get undoTooltip;

  /// No description provided for @redoTooltip.
  ///
  /// In en, this message translates to:
  /// **'Redo (Ctrl+Shift+Z)'**
  String get redoTooltip;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No earlier version yet'**
  String get historyEmpty;

  /// No description provided for @historyEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'A note keeps its earlier versions for 30 days, once you have changed it.'**
  String get historyEmptyHint;

  /// No description provided for @historyBlocks.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 block} other{{count} blocks}}'**
  String historyBlocks(int count);

  /// No description provided for @historyBeforeRestore.
  ///
  /// In en, this message translates to:
  /// **'Before a restore'**
  String get historyBeforeRestore;

  /// No description provided for @historyVersionOf.
  ///
  /// In en, this message translates to:
  /// **'Version of {date}'**
  String historyVersionOf(String date);

  /// No description provided for @historyNoChange.
  ///
  /// In en, this message translates to:
  /// **'This version is the same as the note now.'**
  String get historyNoChange;

  /// No description provided for @historyShowSame.
  ///
  /// In en, this message translates to:
  /// **'Show unchanged blocks'**
  String get historyShowSame;

  /// No description provided for @historyHiddenSame.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unchanged block hidden} other{{count} unchanged blocks hidden}}'**
  String historyHiddenSame(int count);

  /// No description provided for @historyThen.
  ///
  /// In en, this message translates to:
  /// **'Then'**
  String get historyThen;

  /// No description provided for @historyNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get historyNow;

  /// No description provided for @historyChanged.
  ///
  /// In en, this message translates to:
  /// **'Changed: the old text comes back'**
  String get historyChanged;

  /// No description provided for @historyComesBack.
  ///
  /// In en, this message translates to:
  /// **'Comes back'**
  String get historyComesBack;

  /// No description provided for @historyRemoved.
  ///
  /// In en, this message translates to:
  /// **'Removed (it stays in the version kept before the restore)'**
  String get historyRemoved;

  /// No description provided for @historyRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore this version'**
  String get historyRestore;

  /// No description provided for @historyRestoreConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Restore this version?'**
  String get historyRestoreConfirmTitle;

  /// No description provided for @historyRestoreConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'The note goes back to its state of {date}. Its present state is kept in the history first, so you can come back to it.'**
  String historyRestoreConfirmBody(String date);

  /// No description provided for @historyRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored the version of {date}'**
  String historyRestored(String date);

  /// No description provided for @historyFailed.
  ///
  /// In en, this message translates to:
  /// **'The version could not be restored, nothing was changed'**
  String get historyFailed;

  /// No description provided for @slashTodo.
  ///
  /// In en, this message translates to:
  /// **'To-do'**
  String get slashTodo;

  /// No description provided for @slashTodoHint.
  ///
  /// In en, this message translates to:
  /// **'A checkbox item you can tick'**
  String get slashTodoHint;

  /// No description provided for @dueSet.
  ///
  /// In en, this message translates to:
  /// **'Set due date…'**
  String get dueSet;

  /// No description provided for @dueRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove due date'**
  String get dueRemove;

  /// No description provided for @dueTimeHelp.
  ///
  /// In en, this message translates to:
  /// **'Add a time? Cancel keeps the date alone'**
  String get dueTimeHelp;

  /// No description provided for @tasksTitle.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get tasksTitle;

  /// No description provided for @tasksEmpty.
  ///
  /// In en, this message translates to:
  /// **'No open task'**
  String get tasksEmpty;

  /// No description provided for @tasksEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Write \"[ ] \" at the start of a block (or / then To-do) to add one. They all appear here, by note.'**
  String get tasksEmptyHint;

  /// No description provided for @tasksShowDone.
  ///
  /// In en, this message translates to:
  /// **'Show checked tasks'**
  String get tasksShowDone;

  /// No description provided for @tasksAllTags.
  ///
  /// In en, this message translates to:
  /// **'All tags'**
  String get tasksAllTags;

  /// No description provided for @tasksTagFilter.
  ///
  /// In en, this message translates to:
  /// **'Tag'**
  String get tasksTagFilter;

  /// No description provided for @tasksOverdue.
  ///
  /// In en, this message translates to:
  /// **'overdue'**
  String get tasksOverdue;

  /// No description provided for @tasksCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 task} other{{count} tasks}}'**
  String tasksCount(int count);

  /// No description provided for @reminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Task due'**
  String get reminderTitle;

  /// No description provided for @remindersSwitch.
  ///
  /// In en, this message translates to:
  /// **'Remind me of due tasks'**
  String get remindersSwitch;

  /// No description provided for @remindersSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'A notification at the due time, or at 9:00 for a date alone.'**
  String get remindersSwitchHint;

  /// No description provided for @remindersDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked for Cephal: allow them in the system settings, then tap here.'**
  String get remindersDenied;

  /// No description provided for @remindersChannelName.
  ///
  /// In en, this message translates to:
  /// **'Task reminders'**
  String get remindersChannelName;

  /// No description provided for @remindersChannelDescription.
  ///
  /// In en, this message translates to:
  /// **'Notifications for the due dates of your tasks'**
  String get remindersChannelDescription;

  /// No description provided for @findTooltip.
  ///
  /// In en, this message translates to:
  /// **'Find and replace'**
  String get findTooltip;

  /// No description provided for @findHint.
  ///
  /// In en, this message translates to:
  /// **'Find in the note'**
  String get findHint;

  /// No description provided for @replaceHint.
  ///
  /// In en, this message translates to:
  /// **'Replace with'**
  String get replaceHint;

  /// No description provided for @findNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get findNoResults;

  /// No description provided for @findCount.
  ///
  /// In en, this message translates to:
  /// **'{current} of {total}'**
  String findCount(int current, int total);

  /// No description provided for @findPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous (Shift+Enter)'**
  String get findPrevious;

  /// No description provided for @findNext.
  ///
  /// In en, this message translates to:
  /// **'Next (Enter)'**
  String get findNext;

  /// No description provided for @findMatchCase.
  ///
  /// In en, this message translates to:
  /// **'Match case'**
  String get findMatchCase;

  /// No description provided for @findToggleReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get findToggleReplace;

  /// No description provided for @findClose.
  ///
  /// In en, this message translates to:
  /// **'Close (Escape)'**
  String get findClose;

  /// No description provided for @replaceOneAction.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get replaceOneAction;

  /// No description provided for @replaceAllAction.
  ///
  /// In en, this message translates to:
  /// **'Replace all'**
  String get replaceAllAction;

  /// No description provided for @replacedCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 occurrence replaced} other{{count} occurrences replaced}}'**
  String replacedCount(int count);

  /// No description provided for @historyBeforeReplace.
  ///
  /// In en, this message translates to:
  /// **'Before a replace all'**
  String get historyBeforeReplace;

  /// No description provided for @historyBeforeSync.
  ///
  /// In en, this message translates to:
  /// **'Before a sync'**
  String get historyBeforeSync;

  /// No description provided for @pin.
  ///
  /// In en, this message translates to:
  /// **'Pin to the top'**
  String get pin;

  /// No description provided for @pinShort.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get pinShort;

  /// No description provided for @unpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpin;

  /// No description provided for @pinnedSection.
  ///
  /// In en, this message translates to:
  /// **'Pinned (drag to reorder)'**
  String get pinnedSection;

  /// No description provided for @todayNote.
  ///
  /// In en, this message translates to:
  /// **'Today\'s note (Ctrl/Cmd+D)'**
  String get todayNote;

  /// No description provided for @settingsMenu.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsMenu;

  /// No description provided for @dailyFormatMenu.
  ///
  /// In en, this message translates to:
  /// **'Title of the daily note…'**
  String get dailyFormatMenu;

  /// No description provided for @dailyFormatTitle.
  ///
  /// In en, this message translates to:
  /// **'Title of the daily note'**
  String get dailyFormatTitle;

  /// No description provided for @dailyFormatHint.
  ///
  /// In en, this message translates to:
  /// **'The notes of the journal already made change too, with the links to them. A title of your own stays.'**
  String get dailyFormatHint;

  /// No description provided for @dailyFormatDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Title changed for the next days} =1{1 note of the journal renamed} other{{count} notes of the journal renamed}}'**
  String dailyFormatDone(int count);

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @propertiesTooltip.
  ///
  /// In en, this message translates to:
  /// **'Aliases and properties'**
  String get propertiesTooltip;

  /// No description provided for @propertiesNeedText.
  ///
  /// In en, this message translates to:
  /// **'Type something in the note first: an empty note is not kept.'**
  String get propertiesNeedText;

  /// No description provided for @aliasesTitle.
  ///
  /// In en, this message translates to:
  /// **'Aliases'**
  String get aliasesTitle;

  /// No description provided for @aliasesHint.
  ///
  /// In en, this message translates to:
  /// **'Other names of this note: [[an alias]] is a link to it.'**
  String get aliasesHint;

  /// No description provided for @aliasAddHint.
  ///
  /// In en, this message translates to:
  /// **'Add an alias'**
  String get aliasAddHint;

  /// No description provided for @aliasAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get aliasAdd;

  /// No description provided for @aliasRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove this alias (its links become unresolved)'**
  String get aliasRemove;

  /// No description provided for @aliasRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename the alias'**
  String get aliasRenameTitle;

  /// No description provided for @aliasRenameHint.
  ///
  /// In en, this message translates to:
  /// **'The links written with it are rewritten.'**
  String get aliasRenameHint;

  /// No description provided for @aliasEmpty.
  ///
  /// In en, this message translates to:
  /// **'An alias cannot be empty.'**
  String get aliasEmpty;

  /// No description provided for @aliasInvalid.
  ///
  /// In en, this message translates to:
  /// **'An alias cannot hold [ or ].'**
  String get aliasInvalid;

  /// No description provided for @aliasAlreadyThisNote.
  ///
  /// In en, this message translates to:
  /// **'This is already the title or an alias of this note.'**
  String get aliasAlreadyThisNote;

  /// No description provided for @aliasTaken.
  ///
  /// In en, this message translates to:
  /// **'Another note already has this title or alias.'**
  String get aliasTaken;

  /// No description provided for @aliasOf.
  ///
  /// In en, this message translates to:
  /// **'alias of {title}'**
  String aliasOf(String title);

  /// No description provided for @propertiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Properties'**
  String get propertiesTitle;

  /// No description provided for @propertiesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No property yet.'**
  String get propertiesEmpty;

  /// No description provided for @propertyAdd.
  ///
  /// In en, this message translates to:
  /// **'Add a property'**
  String get propertyAdd;

  /// No description provided for @propertyEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit the property'**
  String get propertyEdit;

  /// No description provided for @propertyDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete the property'**
  String get propertyDelete;

  /// No description provided for @propertyKey.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get propertyKey;

  /// No description provided for @propertyValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get propertyValue;

  /// No description provided for @propertyKeyEmpty.
  ///
  /// In en, this message translates to:
  /// **'Give the property a name.'**
  String get propertyKeyEmpty;

  /// No description provided for @propertyKeyTaken.
  ///
  /// In en, this message translates to:
  /// **'This name is already used.'**
  String get propertyKeyTaken;

  /// No description provided for @newFromTemplate.
  ///
  /// In en, this message translates to:
  /// **'New note from a template'**
  String get newFromTemplate;

  /// No description provided for @templatePickTitle.
  ///
  /// In en, this message translates to:
  /// **'New note from a template'**
  String get templatePickTitle;

  /// No description provided for @templatesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No template yet. A template is a note of the Templates folder: write one there, then pick it here.'**
  String get templatesEmpty;

  /// No description provided for @templatesOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Templates folder'**
  String get templatesOpenFolder;

  /// No description provided for @templatesPlaceholders.
  ///
  /// In en, this message translates to:
  /// **'In a template, {placeholders} are filled in.'**
  String templatesPlaceholders(String placeholders);

  /// No description provided for @dailyTemplateMenu.
  ///
  /// In en, this message translates to:
  /// **'Daily note template…'**
  String get dailyTemplateMenu;

  /// No description provided for @dailyTemplateTitle.
  ///
  /// In en, this message translates to:
  /// **'Template of the daily note'**
  String get dailyTemplateTitle;

  /// No description provided for @dailyTemplateNone.
  ///
  /// In en, this message translates to:
  /// **'None (one empty paragraph)'**
  String get dailyTemplateNone;

  /// No description provided for @dailyTemplateHint.
  ///
  /// In en, this message translates to:
  /// **'Used for the next days; the notes already made stay as they are.'**
  String get dailyTemplateHint;

  /// No description provided for @sidebarFold.
  ///
  /// In en, this message translates to:
  /// **'Fold the menu'**
  String get sidebarFold;

  /// No description provided for @sidebarExpand.
  ///
  /// In en, this message translates to:
  /// **'Unfold the menu'**
  String get sidebarExpand;

  /// No description provided for @sidebarToday.
  ///
  /// In en, this message translates to:
  /// **'Today\'s note'**
  String get sidebarToday;

  /// No description provided for @sortMenu.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get sortMenu;

  /// No description provided for @sortManual.
  ///
  /// In en, this message translates to:
  /// **'Manual order'**
  String get sortManual;

  /// No description provided for @sortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title (A to Z)'**
  String get sortTitle;

  /// No description provided for @sortCreated.
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get sortCreated;

  /// No description provided for @sortModified.
  ///
  /// In en, this message translates to:
  /// **'Last modified'**
  String get sortModified;

  /// No description provided for @sortManualShort.
  ///
  /// In en, this message translates to:
  /// **'Manual'**
  String get sortManualShort;

  /// No description provided for @sortTitleShort.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get sortTitleShort;

  /// No description provided for @sortCreatedShort.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get sortCreatedShort;

  /// No description provided for @sortModifiedShort.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get sortModifiedShort;

  /// No description provided for @viewAsList.
  ///
  /// In en, this message translates to:
  /// **'List view'**
  String get viewAsList;

  /// No description provided for @viewAsGrid.
  ///
  /// In en, this message translates to:
  /// **'Grid view'**
  String get viewAsGrid;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark theme'**
  String get themeDark;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light theme'**
  String get themeLight;

  /// No description provided for @breadcrumbMore.
  ///
  /// In en, this message translates to:
  /// **'Other folders of the path'**
  String get breadcrumbMore;

  /// No description provided for @moreActions.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get moreActions;

  /// No description provided for @emptyFolder.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get emptyFolder;

  /// No description provided for @emptyFolderHint.
  ///
  /// In en, this message translates to:
  /// **'Create a note with the button at the bottom right, or drag notes and folders here.'**
  String get emptyFolderHint;

  /// No description provided for @emptyFolderHintList.
  ///
  /// In en, this message translates to:
  /// **'Write a note with the button at the bottom right. Hold it (or right-click it) for a folder, a file and more. You can also drag notes and folders here.'**
  String get emptyFolderHintList;

  /// No description provided for @removePropertyFilter.
  ///
  /// In en, this message translates to:
  /// **'Remove the filter {filter}'**
  String removePropertyFilter(String filter);

  /// No description provided for @semanticMenu.
  ///
  /// In en, this message translates to:
  /// **'Semantic search…'**
  String get semanticMenu;

  /// No description provided for @semanticTitle.
  ///
  /// In en, this message translates to:
  /// **'Semantic search'**
  String get semanticTitle;

  /// No description provided for @semanticExplain.
  ///
  /// In en, this message translates to:
  /// **'Finds notes by what they mean, not only by their words, and shows the related notes under each note. Everything runs on this device.'**
  String get semanticExplain;

  /// No description provided for @semanticSwitch.
  ///
  /// In en, this message translates to:
  /// **'Search by meaning'**
  String get semanticSwitch;

  /// No description provided for @semanticDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Download the model?'**
  String get semanticDownloadTitle;

  /// No description provided for @semanticDownloadBody.
  ///
  /// In en, this message translates to:
  /// **'Semantic search needs a language model of {size} MB (granite-embedding, by IBM, reads French and English), downloaded once from {host}. After that it works without a network, and no text leaves your device.'**
  String semanticDownloadBody(String size, String host);

  /// No description provided for @semanticDownloadAction.
  ///
  /// In en, this message translates to:
  /// **'Download and turn on'**
  String get semanticDownloadAction;

  /// No description provided for @semanticModelChanged.
  ///
  /// In en, this message translates to:
  /// **'Search by meaning has a new model that understands French as well as English. The old one and its index were removed. Turn it on again to download the new model ({size} MB).'**
  String semanticModelChanged(String size);

  /// No description provided for @semanticDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the model… {percent} %'**
  String semanticDownloading(int percent);

  /// No description provided for @semanticDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'The model could not be downloaded. Check the connection and try again.'**
  String get semanticDownloadFailed;

  /// No description provided for @semanticIndexing.
  ///
  /// In en, this message translates to:
  /// **'Reading your notes: {done} of {total} passages'**
  String semanticIndexing(int done, int total);

  /// No description provided for @semanticReady.
  ///
  /// In en, this message translates to:
  /// **'{blocks} passages of {notes} notes are indexed'**
  String semanticReady(int blocks, int notes);

  /// No description provided for @semanticOffBody.
  ///
  /// In en, this message translates to:
  /// **'Turned off, no index is kept and nothing is computed.'**
  String get semanticOffBody;

  /// No description provided for @semanticDeleteModel.
  ///
  /// In en, this message translates to:
  /// **'Delete the downloaded model ({size} MB)'**
  String semanticDeleteModel(String size);

  /// No description provided for @semanticResultsTitle.
  ///
  /// In en, this message translates to:
  /// **'Close in meaning'**
  String get semanticResultsTitle;

  /// No description provided for @semanticMatchPassage.
  ///
  /// In en, this message translates to:
  /// **'Closest passage: {text}'**
  String semanticMatchPassage(String text);

  /// No description provided for @semanticMatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Its title is the closest'**
  String get semanticMatchTitle;

  /// No description provided for @semanticSimilarity.
  ///
  /// In en, this message translates to:
  /// **'Semantic match, {percent} % similar'**
  String semanticSimilarity(int percent);

  /// No description provided for @relatedNotes.
  ///
  /// In en, this message translates to:
  /// **'Related notes'**
  String get relatedNotes;

  /// No description provided for @matchWords.
  ///
  /// In en, this message translates to:
  /// **'Words'**
  String get matchWords;

  /// No description provided for @matchMeaning.
  ///
  /// In en, this message translates to:
  /// **'Meaning · {percent} %'**
  String matchMeaning(int percent);

  /// No description provided for @matchBoth.
  ///
  /// In en, this message translates to:
  /// **'Words + meaning'**
  String get matchBoth;

  /// No description provided for @matchWordsTooltip.
  ///
  /// In en, this message translates to:
  /// **'Found by its words'**
  String get matchWordsTooltip;

  /// No description provided for @localGraphTooltip.
  ///
  /// In en, this message translates to:
  /// **'Local graph'**
  String get localGraphTooltip;

  /// No description provided for @localGraphTitle.
  ///
  /// In en, this message translates to:
  /// **'Local graph'**
  String get localGraphTitle;

  /// No description provided for @globalGraphTitle.
  ///
  /// In en, this message translates to:
  /// **'Graph'**
  String get globalGraphTitle;

  /// No description provided for @graphDepth.
  ///
  /// In en, this message translates to:
  /// **'{levels, plural, =1{1 level} other{{levels} levels}}'**
  String graphDepth(int levels);

  /// No description provided for @graphLinks.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get graphLinks;

  /// No description provided for @graphReferences.
  ///
  /// In en, this message translates to:
  /// **'References'**
  String get graphReferences;

  /// No description provided for @graphTags.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get graphTags;

  /// No description provided for @graphNoLinks.
  ///
  /// In en, this message translates to:
  /// **'No links yet: link this note to others with [[ ]], or give it a tag.'**
  String get graphNoLinks;

  /// No description provided for @graphOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get graphOpen;

  /// No description provided for @graphCentre.
  ///
  /// In en, this message translates to:
  /// **'Centre here'**
  String get graphCentre;

  /// No description provided for @graphNeighbours.
  ///
  /// In en, this message translates to:
  /// **'Neighbours'**
  String get graphNeighbours;

  /// No description provided for @graphConnections.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No connection} =1{1 connection} other{{count} connections}}'**
  String graphConnections(int count);

  /// No description provided for @graphSemantics.
  ///
  /// In en, this message translates to:
  /// **'Graph of {notes} notes and {edges} connections'**
  String graphSemantics(int notes, int edges);

  /// No description provided for @graphPreviousCentre.
  ///
  /// In en, this message translates to:
  /// **'Previous centre'**
  String get graphPreviousCentre;

  /// No description provided for @graphSampled.
  ///
  /// In en, this message translates to:
  /// **'The {shown} most linked notes out of {total}'**
  String graphSampled(int shown, int total);

  /// No description provided for @graphNoteCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 note} other{{count} notes}}'**
  String graphNoteCount(int count);

  /// No description provided for @graphTimeAny.
  ///
  /// In en, this message translates to:
  /// **'Any time'**
  String get graphTimeAny;

  /// No description provided for @graphTimeWeek.
  ///
  /// In en, this message translates to:
  /// **'Last 7 days'**
  String get graphTimeWeek;

  /// No description provided for @graphTimeMonth.
  ///
  /// In en, this message translates to:
  /// **'Last 30 days'**
  String get graphTimeMonth;

  /// No description provided for @graphTimeYear.
  ///
  /// In en, this message translates to:
  /// **'Last year'**
  String get graphTimeYear;

  /// No description provided for @graphTagFilter.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get graphTagFilter;

  /// No description provided for @graphTagFilterTitle.
  ///
  /// In en, this message translates to:
  /// **'Show the notes with these tags'**
  String get graphTagFilterTitle;

  /// No description provided for @graphEmpty.
  ///
  /// In en, this message translates to:
  /// **'No note matches these filters.'**
  String get graphEmpty;

  /// No description provided for @graphClearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear the filters'**
  String get graphClearFilters;

  /// No description provided for @graphApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get graphApply;

  /// No description provided for @switcherHint.
  ///
  /// In en, this message translates to:
  /// **'Go to a note…'**
  String get switcherHint;

  /// No description provided for @switcherRecent.
  ///
  /// In en, this message translates to:
  /// **'Changed last'**
  String get switcherRecent;

  /// No description provided for @switcherEmpty.
  ///
  /// In en, this message translates to:
  /// **'No note has that name.'**
  String get switcherEmpty;

  /// No description provided for @switcherAlias.
  ///
  /// In en, this message translates to:
  /// **'also {alias}'**
  String switcherAlias(String alias);

  /// No description provided for @shortcutsTitle.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get shortcutsTitle;

  /// No description provided for @shortcutsMenu.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get shortcutsMenu;

  /// No description provided for @keyShift.
  ///
  /// In en, this message translates to:
  /// **'Shift'**
  String get keyShift;

  /// No description provided for @keyEnter.
  ///
  /// In en, this message translates to:
  /// **'Enter'**
  String get keyEnter;

  /// No description provided for @keyBackspace.
  ///
  /// In en, this message translates to:
  /// **'Backspace at the start'**
  String get keyBackspace;

  /// No description provided for @shortcutNewNote.
  ///
  /// In en, this message translates to:
  /// **'New quick note, in the Inbox'**
  String get shortcutNewNote;

  /// No description provided for @shortcutToday.
  ///
  /// In en, this message translates to:
  /// **'Note of today'**
  String get shortcutToday;

  /// No description provided for @shortcutGoTo.
  ///
  /// In en, this message translates to:
  /// **'Go to a note by its name'**
  String get shortcutGoTo;

  /// No description provided for @shortcutSearch.
  ///
  /// In en, this message translates to:
  /// **'Search (home) or find in the note'**
  String get shortcutSearch;

  /// No description provided for @shortcutHelp.
  ///
  /// In en, this message translates to:
  /// **'This list'**
  String get shortcutHelp;

  /// No description provided for @shortcutSplit.
  ///
  /// In en, this message translates to:
  /// **'Cut the block at the cursor'**
  String get shortcutSplit;

  /// No description provided for @shortcutMerge.
  ///
  /// In en, this message translates to:
  /// **'Join the block to the one above'**
  String get shortcutMerge;

  /// No description provided for @shortcutMoveBlock.
  ///
  /// In en, this message translates to:
  /// **'Move the block up or down'**
  String get shortcutMoveBlock;

  /// No description provided for @shortcutUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo, redo'**
  String get shortcutUndo;

  /// No description provided for @shortcutStyles.
  ///
  /// In en, this message translates to:
  /// **'Bold, italic, inline code'**
  String get shortcutStyles;

  /// No description provided for @shortcutStrikeHighlight.
  ///
  /// In en, this message translates to:
  /// **'Strikethrough, highlight'**
  String get shortcutStrikeHighlight;

  /// No description provided for @shortcutSelectAcross.
  ///
  /// In en, this message translates to:
  /// **'Select text over several blocks (also by dragging the mouse, or Shift+click)'**
  String get shortcutSelectAcross;

  /// No description provided for @shortcutSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select the whole note, copy it as Markdown'**
  String get shortcutSelectAll;

  /// No description provided for @dropOnNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop on a note to move the block there'**
  String get dropOnNoteTitle;

  /// No description provided for @dropOtherNote.
  ///
  /// In en, this message translates to:
  /// **'Another note…'**
  String get dropOtherNote;

  /// No description provided for @outlineTitle.
  ///
  /// In en, this message translates to:
  /// **'Outline'**
  String get outlineTitle;

  /// No description provided for @outlineTooltip.
  ///
  /// In en, this message translates to:
  /// **'Outline of the note'**
  String get outlineTooltip;

  /// No description provided for @focusModeTooltip.
  ///
  /// In en, this message translates to:
  /// **'Focus mode (F11)'**
  String get focusModeTooltip;

  /// No description provided for @focusModeExit.
  ///
  /// In en, this message translates to:
  /// **'Leave focus mode (Esc)'**
  String get focusModeExit;

  /// No description provided for @statsWords.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 word} other{{count} words}}'**
  String statsWords(int count);

  /// No description provided for @statsCharacters.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 character} other{{count} characters}}'**
  String statsCharacters(int count);

  /// No description provided for @statsReading.
  ///
  /// In en, this message translates to:
  /// **'{minutes} min read'**
  String statsReading(int minutes);

  /// No description provided for @statsSelection.
  ///
  /// In en, this message translates to:
  /// **'Selection: {stats}'**
  String statsSelection(String stats);

  /// No description provided for @linkPreviewOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get linkPreviewOpen;

  /// No description provided for @linkPreviewEmpty.
  ///
  /// In en, this message translates to:
  /// **'This note is empty.'**
  String get linkPreviewEmpty;

  /// No description provided for @linkPreviewHeadingMissing.
  ///
  /// In en, this message translates to:
  /// **'The heading “{heading}” is no longer in this note.'**
  String linkPreviewHeadingMissing(String heading);

  /// No description provided for @linkPreviewNotFound.
  ///
  /// In en, this message translates to:
  /// **'No note has this title yet.'**
  String get linkPreviewNotFound;

  /// No description provided for @linkHeadingsOf.
  ///
  /// In en, this message translates to:
  /// **'Headings of {title}'**
  String linkHeadingsOf(String title);

  /// No description provided for @linkNoHeadings.
  ///
  /// In en, this message translates to:
  /// **'No heading matches'**
  String get linkNoHeadings;

  /// No description provided for @shortcutFocusMode.
  ///
  /// In en, this message translates to:
  /// **'Focus mode'**
  String get shortcutFocusMode;

  /// No description provided for @shortcutBackHome.
  ///
  /// In en, this message translates to:
  /// **'Leave the note for the home screen'**
  String get shortcutBackHome;

  /// No description provided for @linkPreviewAction.
  ///
  /// In en, this message translates to:
  /// **'Preview the note'**
  String get linkPreviewAction;

  /// No description provided for @spellAddToDictionary.
  ///
  /// In en, this message translates to:
  /// **'Add to dictionary'**
  String get spellAddToDictionary;

  /// No description provided for @spellCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Spell check'**
  String get spellCheckTitle;

  /// No description provided for @spellCheckEnable.
  ///
  /// In en, this message translates to:
  /// **'Check spelling'**
  String get spellCheckEnable;

  /// No description provided for @spellCheckLanguagesHint.
  ///
  /// In en, this message translates to:
  /// **'A word known in any of these languages is correct.'**
  String get spellCheckLanguagesHint;

  /// No description provided for @spellCheckUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No spell checker or dictionary was found on this device.'**
  String get spellCheckUnavailable;

  /// No description provided for @spellCheckPersonal.
  ///
  /// In en, this message translates to:
  /// **'Personal dictionary'**
  String get spellCheckPersonal;

  /// No description provided for @spellCheckPersonalEmpty.
  ///
  /// In en, this message translates to:
  /// **'No word added yet.'**
  String get spellCheckPersonalEmpty;

  /// No description provided for @spellLanguageFr.
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get spellLanguageFr;

  /// No description provided for @spellLanguageEn.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get spellLanguageEn;

  /// No description provided for @spellLanguageDe.
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get spellLanguageDe;

  /// No description provided for @spellLanguageEs.
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get spellLanguageEs;

  /// No description provided for @spellLanguageIt.
  ///
  /// In en, this message translates to:
  /// **'Italian'**
  String get spellLanguageIt;

  /// No description provided for @spellLanguageMissing.
  ///
  /// In en, this message translates to:
  /// **'not on this device'**
  String get spellLanguageMissing;

  /// No description provided for @shortcutLinkPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview a link at once (hold while pointing)'**
  String get shortcutLinkPreview;

  /// No description provided for @syncMenu.
  ///
  /// In en, this message translates to:
  /// **'Devices and sync…'**
  String get syncMenu;

  /// No description provided for @syncTitle.
  ///
  /// In en, this message translates to:
  /// **'Devices and sync'**
  String get syncTitle;

  /// No description provided for @syncIntro.
  ///
  /// In en, this message translates to:
  /// **'Your devices keep the same notes, over the local network, with no server and no account. Open this page on the other device too: both must be on the same network.'**
  String get syncIntro;

  /// No description provided for @syncThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get syncThisDevice;

  /// No description provided for @syncPairedDevices.
  ///
  /// In en, this message translates to:
  /// **'Paired devices'**
  String get syncPairedDevices;

  /// No description provided for @syncNoPaired.
  ///
  /// In en, this message translates to:
  /// **'No device paired yet.'**
  String get syncNoPaired;

  /// No description provided for @syncNearby.
  ///
  /// In en, this message translates to:
  /// **'Devices nearby'**
  String get syncNearby;

  /// No description provided for @syncLooking.
  ///
  /// In en, this message translates to:
  /// **'Looking for devices on this network…'**
  String get syncLooking;

  /// No description provided for @syncPair.
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get syncPair;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get syncNow;

  /// No description provided for @syncLast.
  ///
  /// In en, this message translates to:
  /// **'Last sync: {time}'**
  String syncLast(String time);

  /// No description provided for @syncNever.
  ///
  /// In en, this message translates to:
  /// **'Never synced'**
  String get syncNever;

  /// No description provided for @syncRunning.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncRunning;

  /// No description provided for @syncOnNetwork.
  ///
  /// In en, this message translates to:
  /// **'On this network'**
  String get syncOnNetwork;

  /// No description provided for @syncOffNetwork.
  ///
  /// In en, this message translates to:
  /// **'Not on this network'**
  String get syncOffNetwork;

  /// No description provided for @syncForget.
  ///
  /// In en, this message translates to:
  /// **'Forget this device'**
  String get syncForget;

  /// No description provided for @syncForgetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Forget {name}? The two devices stop syncing until you pair them again.'**
  String syncForgetConfirm(String name);

  /// No description provided for @syncPairTitle.
  ///
  /// In en, this message translates to:
  /// **'Pair with {name}'**
  String syncPairTitle(String name);

  /// No description provided for @syncPairCheck.
  ///
  /// In en, this message translates to:
  /// **'Check that the other device shows the same code, then confirm on both.'**
  String get syncPairCheck;

  /// No description provided for @syncCodesMatch.
  ///
  /// In en, this message translates to:
  /// **'The codes match'**
  String get syncCodesMatch;

  /// No description provided for @syncPairWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the other device…'**
  String get syncPairWaiting;

  /// No description provided for @syncPairDone.
  ///
  /// In en, this message translates to:
  /// **'Paired with {name}'**
  String syncPairDone(String name);

  /// No description provided for @syncPairFailed.
  ///
  /// In en, this message translates to:
  /// **'Pairing did not complete.'**
  String get syncPairFailed;

  /// No description provided for @syncCannotStart.
  ///
  /// In en, this message translates to:
  /// **'The sync could not start'**
  String get syncCannotStart;

  /// No description provided for @syncNoAvahi.
  ///
  /// In en, this message translates to:
  /// **'Cephal finds your other devices through Avahi, a service of Linux that is missing or stopped on this computer. To install it, type this in a terminal, then try again:'**
  String get syncNoAvahi;

  /// No description provided for @syncRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get syncRetry;

  /// No description provided for @syncDeniedTitle.
  ///
  /// In en, this message translates to:
  /// **'Cephal may not use the local network'**
  String get syncDeniedTitle;

  /// No description provided for @syncDeniedIos.
  ///
  /// In en, this message translates to:
  /// **'Without it, this device finds no other, and none finds it. Allow “Local Network” in Cephal\'s settings, then come back here.'**
  String get syncDeniedIos;

  /// No description provided for @syncDeniedMac.
  ///
  /// In en, this message translates to:
  /// **'Without it, this Mac finds no other device, and none finds it. Allow Cephal in System Settings › Privacy & Security › Local Network.'**
  String get syncDeniedMac;

  /// No description provided for @syncOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open the settings'**
  String get syncOpenSettings;

  /// No description provided for @syncHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'Nothing found yet?'**
  String get syncHelpTitle;

  /// No description provided for @syncHelpPage.
  ///
  /// In en, this message translates to:
  /// **'Open this same page in Cephal on the other device, and keep both open.'**
  String get syncHelpPage;

  /// No description provided for @syncHelpNetwork.
  ///
  /// In en, this message translates to:
  /// **'Put both on the same Wi-Fi or network. A guest network often keeps devices from seeing each other.'**
  String get syncHelpNetwork;

  /// No description provided for @syncHelpVpn.
  ///
  /// In en, this message translates to:
  /// **'Turn off the VPN, if one of them uses one.'**
  String get syncHelpVpn;

  /// No description provided for @syncHelpThisIphone.
  ///
  /// In en, this message translates to:
  /// **'Check that “Local Network” is on in Cephal\'s settings.'**
  String get syncHelpThisIphone;

  /// No description provided for @syncHelpOtherIphone.
  ///
  /// In en, this message translates to:
  /// **'On an iPhone or iPad: Settings › Privacy & Security › Local Network, turn on Cephal.'**
  String get syncHelpOtherIphone;

  /// No description provided for @syncHelpFirewall.
  ///
  /// In en, this message translates to:
  /// **'If this computer has a firewall, let Cephal through.'**
  String get syncHelpFirewall;

  /// No description provided for @syncRecovered.
  ///
  /// In en, this message translates to:
  /// **'Recovered blocks'**
  String get syncRecovered;

  /// No description provided for @attachmentWaitingForSync.
  ///
  /// In en, this message translates to:
  /// **'Waiting for sync'**
  String get attachmentWaitingForSync;

  /// No description provided for @lockTitle.
  ///
  /// In en, this message translates to:
  /// **'Cephal is locked'**
  String get lockTitle;

  /// No description provided for @lockEnterCode.
  ///
  /// In en, this message translates to:
  /// **'Enter your code'**
  String get lockEnterCode;

  /// No description provided for @lockUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get lockUnlock;

  /// No description provided for @lockWrongCode.
  ///
  /// In en, this message translates to:
  /// **'Wrong code'**
  String get lockWrongCode;

  /// No description provided for @lockWait.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong codes. Try again in {time}.'**
  String lockWait(String time);

  /// No description provided for @lockUseBiometrics.
  ///
  /// In en, this message translates to:
  /// **'Use biometrics'**
  String get lockUseBiometrics;

  /// No description provided for @lockBiometricReason.
  ///
  /// In en, this message translates to:
  /// **'Unlock Cephal'**
  String get lockBiometricReason;

  /// No description provided for @lockForgot.
  ///
  /// In en, this message translates to:
  /// **'Forgot the code?'**
  String get lockForgot;

  /// No description provided for @lockForgotTitle.
  ///
  /// In en, this message translates to:
  /// **'Forgotten code'**
  String get lockForgotTitle;

  /// No description provided for @lockForgotBody.
  ///
  /// In en, this message translates to:
  /// **'The code cannot be recovered. Restoring a backup opens the app again: it replaces every note of this device with the notes of the backup, and removes the lock.'**
  String get lockForgotBody;

  /// No description provided for @lockRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore a backup'**
  String get lockRestore;

  /// No description provided for @lockMenu.
  ///
  /// In en, this message translates to:
  /// **'App lock'**
  String get lockMenu;

  /// No description provided for @lockSwitch.
  ///
  /// In en, this message translates to:
  /// **'Lock with a code'**
  String get lockSwitch;

  /// No description provided for @lockSwitchHint.
  ///
  /// In en, this message translates to:
  /// **'Asked when the app opens and when it comes back'**
  String get lockSwitchHint;

  /// No description provided for @lockNotice.
  ///
  /// In en, this message translates to:
  /// **'The lock keeps others from reading your notes on this screen; it does not encrypt them on the disk. A forgotten code cannot be recovered: only restoring a backup opens the app again, so keep a recent one.'**
  String get lockNotice;

  /// No description provided for @lockChooseCode.
  ///
  /// In en, this message translates to:
  /// **'Choose a code'**
  String get lockChooseCode;

  /// No description provided for @lockCodeHint.
  ///
  /// In en, this message translates to:
  /// **'{min} to {max} digits'**
  String lockCodeHint(int min, int max);

  /// No description provided for @lockCodeAgain.
  ///
  /// In en, this message translates to:
  /// **'Type it again'**
  String get lockCodeAgain;

  /// No description provided for @lockCodesDiffer.
  ///
  /// In en, this message translates to:
  /// **'The two codes differ'**
  String get lockCodesDiffer;

  /// No description provided for @lockCodeInvalid.
  ///
  /// In en, this message translates to:
  /// **'Use {min} to {max} digits'**
  String lockCodeInvalid(int min, int max);

  /// No description provided for @lockCurrentCode.
  ///
  /// In en, this message translates to:
  /// **'Current code'**
  String get lockCurrentCode;

  /// No description provided for @lockChangeCode.
  ///
  /// In en, this message translates to:
  /// **'Change the code'**
  String get lockChangeCode;

  /// No description provided for @lockDelayTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock again after the app is left'**
  String get lockDelayTitle;

  /// No description provided for @lockDelayImmediately.
  ///
  /// In en, this message translates to:
  /// **'Immediately'**
  String get lockDelayImmediately;

  /// No description provided for @lockDelayOneMinute.
  ///
  /// In en, this message translates to:
  /// **'1 minute'**
  String get lockDelayOneMinute;

  /// No description provided for @lockDelayFiveMinutes.
  ///
  /// In en, this message translates to:
  /// **'5 minutes'**
  String get lockDelayFiveMinutes;

  /// No description provided for @lockBiometrics.
  ///
  /// In en, this message translates to:
  /// **'Unlock with biometrics'**
  String get lockBiometrics;

  /// No description provided for @lockBiometricsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No biometrics on this device'**
  String get lockBiometricsUnavailable;

  /// No description provided for @lockEnabled.
  ///
  /// In en, this message translates to:
  /// **'App lock on'**
  String get lockEnabled;

  /// No description provided for @lockDisabled.
  ///
  /// In en, this message translates to:
  /// **'App lock off'**
  String get lockDisabled;

  /// No description provided for @lockCodeChanged.
  ///
  /// In en, this message translates to:
  /// **'Code changed'**
  String get lockCodeChanged;

  /// No description provided for @lockNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get lockNext;

  /// No description provided for @syncStatusTitle.
  ///
  /// In en, this message translates to:
  /// **'Sync'**
  String get syncStatusTitle;

  /// No description provided for @syncStatusRunning.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get syncStatusRunning;

  /// No description provided for @syncStatusError.
  ///
  /// In en, this message translates to:
  /// **'Sync failed with {devices}'**
  String syncStatusError(String devices);

  /// No description provided for @syncStatusCannotStart.
  ///
  /// In en, this message translates to:
  /// **'Sync could not start'**
  String get syncStatusCannotStart;

  /// No description provided for @syncStatusNever.
  ///
  /// In en, this message translates to:
  /// **'Not synced yet'**
  String get syncStatusNever;

  /// No description provided for @syncStatusJustNow.
  ///
  /// In en, this message translates to:
  /// **'Synced just now'**
  String get syncStatusJustNow;

  /// No description provided for @syncStatusMinutes.
  ///
  /// In en, this message translates to:
  /// **'Synced {n} min ago'**
  String syncStatusMinutes(int n);

  /// No description provided for @syncStatusHours.
  ///
  /// In en, this message translates to:
  /// **'Synced {n} h ago'**
  String syncStatusHours(int n);

  /// No description provided for @syncStatusOn.
  ///
  /// In en, this message translates to:
  /// **'Synced on {date}'**
  String syncStatusOn(String date);

  /// No description provided for @syncRenameThis.
  ///
  /// In en, this message translates to:
  /// **'Rename this device'**
  String get syncRenameThis;

  /// No description provided for @syncRenameThisHint.
  ///
  /// In en, this message translates to:
  /// **'The name shown on the devices you pair from now on.'**
  String get syncRenameThisHint;

  /// No description provided for @syncRenamePeer.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get syncRenamePeer;

  /// No description provided for @syncRenamePeerHint.
  ///
  /// In en, this message translates to:
  /// **'Only on this device: the other one keeps its own name.'**
  String get syncRenamePeerHint;

  /// No description provided for @syncNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get syncNameLabel;

  /// No description provided for @syncNameDefault.
  ///
  /// In en, this message translates to:
  /// **'Leave empty for the computer\'s name ({name})'**
  String syncNameDefault(String name);

  /// No description provided for @openBeside.
  ///
  /// In en, this message translates to:
  /// **'Open beside'**
  String get openBeside;

  /// No description provided for @closePane.
  ///
  /// In en, this message translates to:
  /// **'Close this pane'**
  String get closePane;

  /// No description provided for @captureMenu.
  ///
  /// In en, this message translates to:
  /// **'Global capture'**
  String get captureMenu;

  /// No description provided for @captureIntro.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts that work from any app, even when Cephal is behind other windows or minimised.'**
  String get captureIntro;

  /// No description provided for @captureShortcut.
  ///
  /// In en, this message translates to:
  /// **'New note'**
  String get captureShortcut;

  /// No description provided for @captureChange.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get captureChange;

  /// No description provided for @captureReset.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get captureReset;

  /// No description provided for @captureReady.
  ///
  /// In en, this message translates to:
  /// **'Works from any app'**
  String get captureReady;

  /// No description provided for @captureRegistering.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the system…'**
  String get captureRegistering;

  /// No description provided for @captureFailed.
  ///
  /// In en, this message translates to:
  /// **'The system refused this shortcut: another app may already use it, or this desktop has no global shortcuts (on Wayland they need the GlobalShortcuts portal). Try another one.'**
  String get captureFailed;

  /// No description provided for @captureCommandHint.
  ///
  /// In en, this message translates to:
  /// **'You can make the shortcut in the system settings instead. On GNOME: Settings › Keyboard › View and Customize Shortcuts › Custom Shortcuts, add one with this command. It opens a new Inbox note, starting Cephal if needed.'**
  String get captureCommandHint;

  /// No description provided for @captureCommandCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy the command'**
  String get captureCommandCopy;

  /// No description provided for @captureCommandCopied.
  ///
  /// In en, this message translates to:
  /// **'Command copied'**
  String get captureCommandCopied;

  /// No description provided for @captureRecordTitle.
  ///
  /// In en, this message translates to:
  /// **'New shortcut'**
  String get captureRecordTitle;

  /// No description provided for @captureRecordHint.
  ///
  /// In en, this message translates to:
  /// **'Press the new shortcut: a key with Ctrl, Alt or Super (Cmd on macOS). Esc cancels.'**
  String get captureRecordHint;

  /// No description provided for @captureTray.
  ///
  /// In en, this message translates to:
  /// **'Keep Cephal in the tray'**
  String get captureTray;

  /// No description provided for @captureTrayHint.
  ///
  /// In en, this message translates to:
  /// **'When its window is closed, Cephal keeps running: the shortcut and task reminders still work. Quit from the tray icon\'s menu.'**
  String get captureTrayHint;

  /// No description provided for @captureTrayOpen.
  ///
  /// In en, this message translates to:
  /// **'Open Cephal'**
  String get captureTrayOpen;

  /// No description provided for @captureTrayQuit.
  ///
  /// In en, this message translates to:
  /// **'Quit Cephal'**
  String get captureTrayQuit;

  /// No description provided for @captureTrayVoiceNote.
  ///
  /// In en, this message translates to:
  /// **'Voice note'**
  String get captureTrayVoiceNote;

  /// No description provided for @captureTrayStopVoiceNote.
  ///
  /// In en, this message translates to:
  /// **'Stop the voice note'**
  String get captureTrayStopVoiceNote;

  /// No description provided for @captureTraySavingVoiceNote.
  ///
  /// In en, this message translates to:
  /// **'Saving the voice note…'**
  String get captureTraySavingVoiceNote;

  /// No description provided for @captureVoiceShortcut.
  ///
  /// In en, this message translates to:
  /// **'Voice note'**
  String get captureVoiceShortcut;

  /// No description provided for @captureVoiceHint.
  ///
  /// In en, this message translates to:
  /// **'Starts a voice note from any app, in a small window that shows the time and your voice. Press it again, or Enter, to stop and save; Esc cancels.'**
  String get captureVoiceHint;

  /// No description provided for @captureVoiceCommandHint.
  ///
  /// In en, this message translates to:
  /// **'You can make this shortcut in the system settings instead. On GNOME: Settings › Keyboard › View and Customize Shortcuts › Custom Shortcuts, add one with this command. It starts a voice note, or stops the one going on and saves it.'**
  String get captureVoiceCommandHint;

  /// No description provided for @recorderRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get recorderRecording;

  /// No description provided for @recorderStop.
  ///
  /// In en, this message translates to:
  /// **'Stop and save'**
  String get recorderStop;

  /// No description provided for @recorderKeys.
  ///
  /// In en, this message translates to:
  /// **'Enter: stop and save · Esc: cancel'**
  String get recorderKeys;

  /// No description provided for @recorderSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved in the Inbox'**
  String get recorderSaved;

  /// No description provided for @recorderOpen.
  ///
  /// In en, this message translates to:
  /// **'Open the note'**
  String get recorderOpen;

  /// No description provided for @recorderDoneKeys.
  ///
  /// In en, this message translates to:
  /// **'Enter: open the note · Esc: close'**
  String get recorderDoneKeys;

  /// No description provided for @recorderCloseKey.
  ///
  /// In en, this message translates to:
  /// **'Esc: close'**
  String get recorderCloseKey;

  /// No description provided for @shortcutGlobalCapture.
  ///
  /// In en, this message translates to:
  /// **'New note from any app'**
  String get shortcutGlobalCapture;

  /// No description provided for @shortcutGlobalVoiceNote.
  ///
  /// In en, this message translates to:
  /// **'Voice note from any app'**
  String get shortcutGlobalVoiceNote;

  /// No description provided for @addFile.
  ///
  /// In en, this message translates to:
  /// **'Add file'**
  String get addFile;

  /// No description provided for @slashFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get slashFile;

  /// No description provided for @slashFileHint.
  ///
  /// In en, this message translates to:
  /// **'Attach any file'**
  String get slashFileHint;

  /// No description provided for @slashVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice recording'**
  String get slashVoice;

  /// No description provided for @slashVoiceHint.
  ///
  /// In en, this message translates to:
  /// **'Record and write out here'**
  String get slashVoiceHint;

  /// No description provided for @decimalSeparator.
  ///
  /// In en, this message translates to:
  /// **'.'**
  String get decimalSeparator;

  /// No description provided for @sizeBytes.
  ///
  /// In en, this message translates to:
  /// **'{count} B'**
  String sizeBytes(int count);

  /// No description provided for @sizeKilobytes.
  ///
  /// In en, this message translates to:
  /// **'{size} KB'**
  String sizeKilobytes(String size);

  /// No description provided for @sizeMegabytes.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String sizeMegabytes(String size);

  /// No description provided for @sizeGigabytes.
  ///
  /// In en, this message translates to:
  /// **'{size} GB'**
  String sizeGigabytes(String size);

  /// No description provided for @fileOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get fileOpen;

  /// No description provided for @fileOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'No app could open this file'**
  String get fileOpenFailed;

  /// No description provided for @fileSaveCopy.
  ///
  /// In en, this message translates to:
  /// **'Save a copy'**
  String get fileSaveCopy;

  /// No description provided for @fileSaved.
  ///
  /// In en, this message translates to:
  /// **'{name} saved'**
  String fileSaved(String name);

  /// No description provided for @fileSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The copy could not be saved'**
  String get fileSaveFailed;

  /// No description provided for @fileLargeTitle.
  ///
  /// In en, this message translates to:
  /// **'Add a large file?'**
  String get fileLargeTitle;

  /// No description provided for @fileLargeBody.
  ///
  /// In en, this message translates to:
  /// **'{name} is {size}. It will be copied into Cephal, into its backups and onto every synced device.'**
  String fileLargeBody(String name, String size);

  /// No description provided for @fileLargeAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get fileLargeAdd;

  /// No description provided for @fileDropHere.
  ///
  /// In en, this message translates to:
  /// **'Drop to attach to this note'**
  String get fileDropHere;

  /// No description provided for @attachmentMissing.
  ///
  /// In en, this message translates to:
  /// **'File not found'**
  String get attachmentMissing;

  /// No description provided for @blockIndent.
  ///
  /// In en, this message translates to:
  /// **'Indent'**
  String get blockIndent;

  /// No description provided for @blockOutdent.
  ///
  /// In en, this message translates to:
  /// **'Outdent'**
  String get blockOutdent;

  /// No description provided for @shortcutIndent.
  ///
  /// In en, this message translates to:
  /// **'Nest the block under the one above, or take it out'**
  String get shortcutIndent;

  /// No description provided for @blockFold.
  ///
  /// In en, this message translates to:
  /// **'Fold'**
  String get blockFold;

  /// No description provided for @blockUnfold.
  ///
  /// In en, this message translates to:
  /// **'Unfold'**
  String get blockUnfold;

  /// No description provided for @shortcutFold.
  ///
  /// In en, this message translates to:
  /// **'Fold or unfold the block'**
  String get shortcutFold;

  /// No description provided for @keySwipeRight.
  ///
  /// In en, this message translates to:
  /// **'Swipe →'**
  String get keySwipeRight;

  /// No description provided for @shortcutParentFolder.
  ///
  /// In en, this message translates to:
  /// **'Up to the parent folder (home list: one finger, or two on the trackpad)'**
  String get shortcutParentFolder;

  /// No description provided for @syncErrorUnreachable.
  ///
  /// In en, this message translates to:
  /// **'Does not answer: open Cephal on that device, on the same Wi-Fi network'**
  String get syncErrorUnreachable;

  /// No description provided for @syncErrorTimeout.
  ///
  /// In en, this message translates to:
  /// **'Did not answer in time: try again'**
  String get syncErrorTimeout;

  /// No description provided for @syncErrorUnpaired.
  ///
  /// In en, this message translates to:
  /// **'No longer knows this device: forget it, then pair them again'**
  String get syncErrorUnpaired;

  /// No description provided for @syncErrorInterrupted.
  ///
  /// In en, this message translates to:
  /// **'The connection broke during sync: it will start again on its own'**
  String get syncErrorInterrupted;

  /// No description provided for @syncErrorOther.
  ///
  /// In en, this message translates to:
  /// **'Sync failed'**
  String get syncErrorOther;

  /// No description provided for @syncErrorDetail.
  ///
  /// In en, this message translates to:
  /// **'details'**
  String get syncErrorDetail;

  /// No description provided for @syncErrorClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get syncErrorClose;

  /// No description provided for @syncErrorCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get syncErrorCopy;

  /// No description provided for @syncUpdateNeeded.
  ///
  /// In en, this message translates to:
  /// **'This device and this one run different versions of Cephal: update both to sync'**
  String get syncUpdateNeeded;

  /// No description provided for @voiceNote.
  ///
  /// In en, this message translates to:
  /// **'Voice note'**
  String get voiceNote;

  /// No description provided for @voiceNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Voice note {when}'**
  String voiceNoteTitle(String when);

  /// No description provided for @voiceStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get voiceStop;

  /// No description provided for @voiceClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get voiceClose;

  /// No description provided for @voiceNoMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Cephal may not use the microphone. Allow it in the system settings.'**
  String get voiceNoMicrophone;

  /// No description provided for @voiceRecordingFailed.
  ///
  /// In en, this message translates to:
  /// **'The recording could not start.'**
  String get voiceRecordingFailed;

  /// No description provided for @voiceRecordingBroken.
  ///
  /// In en, this message translates to:
  /// **'The recording failed: nothing was kept.'**
  String get voiceRecordingBroken;

  /// No description provided for @voiceSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The voice note could not be saved.'**
  String get voiceSaveFailed;

  /// No description provided for @voiceDownloadAsk.
  ///
  /// In en, this message translates to:
  /// **'To write out what you said, Cephal needs a speech model of {mb} MB, downloaded once from huggingface.co. The recording and its text stay on this device.'**
  String voiceDownloadAsk(String mb);

  /// No description provided for @voiceDownload.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get voiceDownload;

  /// No description provided for @voiceWithoutText.
  ///
  /// In en, this message translates to:
  /// **'Keep the recording only'**
  String get voiceWithoutText;

  /// No description provided for @voiceDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the speech model…'**
  String get voiceDownloading;

  /// No description provided for @voiceDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'The download failed. Check the connection and try again.'**
  String get voiceDownloadFailed;

  /// No description provided for @voiceTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Writing out what you said…'**
  String get voiceTranscribing;

  /// No description provided for @voiceModelMenu.
  ///
  /// In en, this message translates to:
  /// **'Voice notes…'**
  String get voiceModelMenu;

  /// No description provided for @voiceModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Voice notes'**
  String get voiceModelTitle;

  /// No description provided for @voiceModelExplain.
  ///
  /// In en, this message translates to:
  /// **'The text of a voice note is written out on this device by a speech model. It is downloaded once from huggingface.co; the recordings and their text never leave the device.'**
  String get voiceModelExplain;

  /// No description provided for @voiceModelInstalled.
  ///
  /// In en, this message translates to:
  /// **'The speech model is on this device ({size} MB).'**
  String voiceModelInstalled(String size);

  /// No description provided for @voiceModelMissing.
  ///
  /// In en, this message translates to:
  /// **'The speech model is not on this device: voice notes keep the recording alone until it is downloaded.'**
  String get voiceModelMissing;

  /// No description provided for @voiceModelDownloadTitle.
  ///
  /// In en, this message translates to:
  /// **'Download the speech model?'**
  String get voiceModelDownloadTitle;

  /// No description provided for @voiceModelDownloadAction.
  ///
  /// In en, this message translates to:
  /// **'Download the model ({size} MB)'**
  String voiceModelDownloadAction(String size);

  /// No description provided for @voiceModelDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading the speech model… {percent} %'**
  String voiceModelDownloading(int percent);

  /// No description provided for @voiceModelDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete the model'**
  String get voiceModelDelete;

  /// No description provided for @voiceTranscriptionFailed.
  ///
  /// In en, this message translates to:
  /// **'The text could not be written out. The recording is kept. Cause:'**
  String get voiceTranscriptionFailed;

  /// No description provided for @voiceRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get voiceRetry;

  /// No description provided for @dictationShow.
  ///
  /// In en, this message translates to:
  /// **'Show the recording'**
  String get dictationShow;

  /// No description provided for @dictationHide.
  ///
  /// In en, this message translates to:
  /// **'Hide the recording'**
  String get dictationHide;

  /// No description provided for @dictate.
  ///
  /// In en, this message translates to:
  /// **'Dictate'**
  String get dictate;

  /// No description provided for @audioPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get audioPlay;

  /// No description provided for @audioPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get audioPause;

  /// No description provided for @audioMissing.
  ///
  /// In en, this message translates to:
  /// **'The recording is missing on this device.'**
  String get audioMissing;

  /// No description provided for @slashQuery.
  ///
  /// In en, this message translates to:
  /// **'Query'**
  String get slashQuery;

  /// No description provided for @slashQueryHint.
  ///
  /// In en, this message translates to:
  /// **'A live list of notes, tasks or blocks'**
  String get slashQueryHint;

  /// No description provided for @slashTable.
  ///
  /// In en, this message translates to:
  /// **'Table'**
  String get slashTable;

  /// No description provided for @slashTableHint.
  ///
  /// In en, this message translates to:
  /// **'A grid of rows and columns'**
  String get slashTableHint;

  /// No description provided for @tableRowAbove.
  ///
  /// In en, this message translates to:
  /// **'Insert row above'**
  String get tableRowAbove;

  /// No description provided for @tableRowBelow.
  ///
  /// In en, this message translates to:
  /// **'Insert row below'**
  String get tableRowBelow;

  /// No description provided for @tableRowUp.
  ///
  /// In en, this message translates to:
  /// **'Move row up'**
  String get tableRowUp;

  /// No description provided for @tableRowDown.
  ///
  /// In en, this message translates to:
  /// **'Move row down'**
  String get tableRowDown;

  /// No description provided for @tableRowDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete row'**
  String get tableRowDelete;

  /// No description provided for @tableColumnLeft.
  ///
  /// In en, this message translates to:
  /// **'Insert column left'**
  String get tableColumnLeft;

  /// No description provided for @tableColumnRight.
  ///
  /// In en, this message translates to:
  /// **'Insert column right'**
  String get tableColumnRight;

  /// No description provided for @tableColumnMoveLeft.
  ///
  /// In en, this message translates to:
  /// **'Move column left'**
  String get tableColumnMoveLeft;

  /// No description provided for @tableColumnMoveRight.
  ///
  /// In en, this message translates to:
  /// **'Move column right'**
  String get tableColumnMoveRight;

  /// No description provided for @tableColumnDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete column'**
  String get tableColumnDelete;

  /// No description provided for @tableAlignLeft.
  ///
  /// In en, this message translates to:
  /// **'Align left'**
  String get tableAlignLeft;

  /// No description provided for @tableAlignCenter.
  ///
  /// In en, this message translates to:
  /// **'Center'**
  String get tableAlignCenter;

  /// No description provided for @tableAlignRight.
  ///
  /// In en, this message translates to:
  /// **'Align right'**
  String get tableAlignRight;

  /// No description provided for @tableDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete table'**
  String get tableDelete;

  /// No description provided for @tableAddRow.
  ///
  /// In en, this message translates to:
  /// **'Add a row'**
  String get tableAddRow;

  /// No description provided for @tableAddColumn.
  ///
  /// In en, this message translates to:
  /// **'Add a column'**
  String get tableAddColumn;

  /// No description provided for @queryHint.
  ///
  /// In en, this message translates to:
  /// **'Type a query: #tag is:open due:week sort:due'**
  String get queryHint;

  /// No description provided for @queryCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Nothing matches} =1{1 result} other{{count} results}}'**
  String queryCount(int count);

  /// No description provided for @queryCountOf.
  ///
  /// In en, this message translates to:
  /// **'{shown} of {total} results'**
  String queryCountOf(int shown, int total);

  /// No description provided for @queryShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more'**
  String queryShowMore(int count);

  /// No description provided for @queryFailed.
  ///
  /// In en, this message translates to:
  /// **'The query could not run.'**
  String get queryFailed;

  /// No description provided for @queryErrorEmpty.
  ///
  /// In en, this message translates to:
  /// **'Type a query: words, #tags, key:value, is:task…'**
  String get queryErrorEmpty;

  /// No description provided for @queryErrorUnclosedQuote.
  ///
  /// In en, this message translates to:
  /// **'A quote is not closed.'**
  String get queryErrorUnclosedQuote;

  /// No description provided for @queryErrorParentheses.
  ///
  /// In en, this message translates to:
  /// **'The parentheses do not match.'**
  String get queryErrorParentheses;

  /// No description provided for @queryErrorEmptyGroup.
  ///
  /// In en, this message translates to:
  /// **'There is nothing between the parentheses.'**
  String get queryErrorEmptyGroup;

  /// No description provided for @queryErrorOr.
  ///
  /// In en, this message translates to:
  /// **'OR needs a term on each side.'**
  String get queryErrorOr;

  /// No description provided for @queryErrorIs.
  ///
  /// In en, this message translates to:
  /// **'{word}: use is:task, is:open, is:done or is:block.'**
  String queryErrorIs(String word);

  /// No description provided for @queryErrorDate.
  ///
  /// In en, this message translates to:
  /// **'{word}: write a date as 2026-12-24, >2026-12-01, 2026-12-01..2026-12-31 or 30d.'**
  String queryErrorDate(String word);

  /// No description provided for @queryErrorDue.
  ///
  /// In en, this message translates to:
  /// **'{word}: use a date (2026-12-24, <2026-12-24, 2026-12-01..2026-12-31), today, week, overdue or none.'**
  String queryErrorDue(String word);

  /// No description provided for @queryErrorComparison.
  ///
  /// In en, this message translates to:
  /// **'{word}: there is nothing to compare with.'**
  String queryErrorComparison(String word);

  /// No description provided for @queryErrorSort.
  ///
  /// In en, this message translates to:
  /// **'{word}: sort by title, created, modified or due, with -asc or -desc.'**
  String queryErrorSort(String word);

  /// No description provided for @queryErrorSortDue.
  ///
  /// In en, this message translates to:
  /// **'sort:due sorts tasks: add is:task.'**
  String get queryErrorSortDue;

  /// No description provided for @queryErrorLimit.
  ///
  /// In en, this message translates to:
  /// **'{word}: the limit is a number above 0.'**
  String queryErrorLimit(String word);

  /// No description provided for @queryErrorView.
  ///
  /// In en, this message translates to:
  /// **'{word}: use view:list or view:board.'**
  String queryErrorView(String word);

  /// No description provided for @queryErrorGroup.
  ///
  /// In en, this message translates to:
  /// **'{word}: group by a property (group:status), group:#tag, or for tasks group:state or group:due.'**
  String queryErrorGroup(String word);

  /// No description provided for @queryErrorBoardGroup.
  ///
  /// In en, this message translates to:
  /// **'A board of notes needs its columns: add group:status (a property) or group:#tag.'**
  String get queryErrorBoardGroup;

  /// No description provided for @queryErrorBoardBlocks.
  ///
  /// In en, this message translates to:
  /// **'A board shows notes or tasks, not blocks.'**
  String get queryErrorBoardBlocks;

  /// No description provided for @queryErrorGroupTasks.
  ///
  /// In en, this message translates to:
  /// **'{word} groups tasks: add is:task.'**
  String queryErrorGroupTasks(String word);

  /// No description provided for @queryErrorShow.
  ///
  /// In en, this message translates to:
  /// **'{word}: a card shows three properties at most.'**
  String queryErrorShow(String word);

  /// No description provided for @queryErrorOption.
  ///
  /// In en, this message translates to:
  /// **'{word} goes outside parentheses, OR and -.'**
  String queryErrorOption(String word);

  /// No description provided for @queryErrorNegatedKind.
  ///
  /// In en, this message translates to:
  /// **'{word} cannot be excluded.'**
  String queryErrorNegatedKind(String word);

  /// No description provided for @queryErrorMixed.
  ///
  /// In en, this message translates to:
  /// **'A query lists tasks or blocks, not both.'**
  String get queryErrorMixed;

  /// No description provided for @queryErrorBlockTerm.
  ///
  /// In en, this message translates to:
  /// **'is:block needs a word, a phrase or a #tag to look for.'**
  String get queryErrorBlockTerm;

  /// No description provided for @addButtonTooltip.
  ///
  /// In en, this message translates to:
  /// **'{tap} · long press: {longPress}'**
  String addButtonTooltip(String tap, String longPress);

  /// No description provided for @addButtonTitle.
  ///
  /// In en, this message translates to:
  /// **'Capture button'**
  String get addButtonTitle;

  /// No description provided for @addButtonNoteHere.
  ///
  /// In en, this message translates to:
  /// **'Note in the folder shown'**
  String get addButtonNoteHere;

  /// No description provided for @addButtonNoteInbox.
  ///
  /// In en, this message translates to:
  /// **'Note in the Inbox'**
  String get addButtonNoteInbox;

  /// No description provided for @addButtonTap.
  ///
  /// In en, this message translates to:
  /// **'Tap'**
  String get addButtonTap;

  /// No description provided for @addButtonLongPress.
  ///
  /// In en, this message translates to:
  /// **'Long press'**
  String get addButtonLongPress;

  /// No description provided for @addButtonLongPressMouse.
  ///
  /// In en, this message translates to:
  /// **'Long press or right click'**
  String get addButtonLongPressMouse;

  /// No description provided for @addButtonList.
  ///
  /// In en, this message translates to:
  /// **'List of actions'**
  String get addButtonList;

  /// No description provided for @addButtonListHint.
  ///
  /// In en, this message translates to:
  /// **'Opens above the button'**
  String get addButtonListHint;

  /// No description provided for @addButtonInList.
  ///
  /// In en, this message translates to:
  /// **'In the list'**
  String get addButtonInList;

  /// No description provided for @addButtonInListHint.
  ///
  /// In en, this message translates to:
  /// **'New folders, photos, voice notes, files and notes from a template go into the folder shown.'**
  String get addButtonInListHint;

  /// No description provided for @addButtonTemplate.
  ///
  /// In en, this message translates to:
  /// **'Note from a template'**
  String get addButtonTemplate;

  /// No description provided for @addButtonFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a file'**
  String get addButtonFile;

  /// No description provided for @addButtonPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get addButtonPhoto;

  /// No description provided for @addButtonChoosePhoto.
  ///
  /// In en, this message translates to:
  /// **'Choose photos'**
  String get addButtonChoosePhoto;

  /// No description provided for @addButtonMicrophone.
  ///
  /// In en, this message translates to:
  /// **'Microphone button'**
  String get addButtonMicrophone;

  /// No description provided for @addButtonMicrophoneHint.
  ///
  /// In en, this message translates to:
  /// **'Above the capture button: a voice note in one tap, in the Inbox'**
  String get addButtonMicrophoneHint;

  /// No description provided for @photoAdded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Photo added to the folder shown} other{{count} photos added to the folder shown}}'**
  String photoAdded(int count);

  /// No description provided for @photosPartly.
  ///
  /// In en, this message translates to:
  /// **'{added} added, {failed} could not be'**
  String photosPartly(int added, int failed);

  /// No description provided for @photoFailed.
  ///
  /// In en, this message translates to:
  /// **'The photo could not be added'**
  String get photoFailed;

  /// No description provided for @photoRefused.
  ///
  /// In en, this message translates to:
  /// **'Cephal may not use the camera. Allow it in the system settings.'**
  String get photoRefused;

  /// No description provided for @photoRecovered.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Photo added} other{{count} photos added}}'**
  String photoRecovered(int count);

  /// No description provided for @fileAdded.
  ///
  /// In en, this message translates to:
  /// **'File added to the folder shown'**
  String get fileAdded;

  /// No description provided for @fileAddFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be added'**
  String get fileAddFailed;

  /// No description provided for @settingsKeywordsAddButton.
  ///
  /// In en, this message translates to:
  /// **'add button, floating button, pencil, new note, new folder, create folder, quick note, Inbox, long press, swap, photo, camera, photo library, gallery, voice, microphone, file, template'**
  String get settingsKeywordsAddButton;

  /// No description provided for @queryHintKind.
  ///
  /// In en, this message translates to:
  /// **'tasks (task, open, done) or blocks'**
  String get queryHintKind;

  /// No description provided for @queryHintDue.
  ///
  /// In en, this message translates to:
  /// **'tasks by due date'**
  String get queryHintDue;

  /// No description provided for @queryHintFolder.
  ///
  /// In en, this message translates to:
  /// **'a folder and its sub-folders'**
  String get queryHintFolder;

  /// No description provided for @queryHintRoot.
  ///
  /// In en, this message translates to:
  /// **'the notes in no folder'**
  String get queryHintRoot;

  /// No description provided for @queryHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'Query help'**
  String get queryHelpTitle;

  /// No description provided for @queryGuideTitle.
  ///
  /// In en, this message translates to:
  /// **'Query syntax'**
  String get queryGuideTitle;

  /// No description provided for @queryGuideIntro.
  ///
  /// In en, this message translates to:
  /// **'A query lists the notes, tasks or blocks that match it, and stays up to date. Write one in a query block: type / in a note, then Query. The search bar of the home screen reads the same words, tags, properties, -, OR, parentheses, created: and modified:.'**
  String get queryGuideIntro;

  /// No description provided for @queryGuideExamplesCopy.
  ///
  /// In en, this message translates to:
  /// **'Examples (tap one to copy it)'**
  String get queryGuideExamplesCopy;

  /// No description provided for @queryGuideCopied.
  ///
  /// In en, this message translates to:
  /// **'Query copied'**
  String get queryGuideCopied;

  /// No description provided for @queryGuideBasics.
  ///
  /// In en, this message translates to:
  /// **'Combining terms'**
  String get queryGuideBasics;

  /// No description provided for @queryGuideContent.
  ///
  /// In en, this message translates to:
  /// **'What the notes hold'**
  String get queryGuideContent;

  /// No description provided for @queryGuideTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks and blocks'**
  String get queryGuideTasks;

  /// No description provided for @queryGuidePlace.
  ///
  /// In en, this message translates to:
  /// **'Where'**
  String get queryGuidePlace;

  /// No description provided for @queryGuideDates.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get queryGuideDates;

  /// No description provided for @queryGuideDisplay.
  ///
  /// In en, this message translates to:
  /// **'How the results are shown'**
  String get queryGuideDisplay;

  /// No description provided for @queryGuideDisplayIntro.
  ///
  /// In en, this message translates to:
  /// **'These options go at the top level of the query: not inside parentheses, not after a -.'**
  String get queryGuideDisplayIntro;

  /// No description provided for @queryGuideAnd.
  ///
  /// In en, this message translates to:
  /// **'Notes that hold both words: terms separated by spaces must all match.'**
  String get queryGuideAnd;

  /// No description provided for @queryGuidePhrase.
  ///
  /// In en, this message translates to:
  /// **'These words together, in this order.'**
  String get queryGuidePhrase;

  /// No description provided for @queryGuideOr.
  ///
  /// In en, this message translates to:
  /// **'Either one. OR, in capitals, binds tighter than a space: tea OR coffee cake reads (tea OR coffee) and cake.'**
  String get queryGuideOr;

  /// No description provided for @queryGuideNot.
  ///
  /// In en, this message translates to:
  /// **'A - before a term leaves out what matches it.'**
  String get queryGuideNot;

  /// No description provided for @queryGuideGroup.
  ///
  /// In en, this message translates to:
  /// **'Parentheses group terms.'**
  String get queryGuideGroup;

  /// No description provided for @queryGuideTag.
  ///
  /// In en, this message translates to:
  /// **'Notes with this tag or a tag nested in it (#idea/later). A tag in the title covers the whole note; a tag in a block covers the blocks nested under it.'**
  String get queryGuideTag;

  /// No description provided for @queryGuideProperty.
  ///
  /// In en, this message translates to:
  /// **'Notes whose property status contains done, capitals or not.'**
  String get queryGuideProperty;

  /// No description provided for @queryGuideCompare.
  ///
  /// In en, this message translates to:
  /// **'Numbers, dates and text compare with >, >=, <, <=, or a range a..b; * leaves an end open (10..*).'**
  String get queryGuideCompare;

  /// No description provided for @queryGuideIsTask.
  ///
  /// In en, this message translates to:
  /// **'Tasks instead of notes, ticked or not.'**
  String get queryGuideIsTask;

  /// No description provided for @queryGuideIsOpen.
  ///
  /// In en, this message translates to:
  /// **'Tasks still to do, or done.'**
  String get queryGuideIsOpen;

  /// No description provided for @queryGuideDueWords.
  ///
  /// In en, this message translates to:
  /// **'Tasks by due date: due today; from today to six days on; past their date and not done; with no date.'**
  String get queryGuideDueWords;

  /// No description provided for @queryGuideDueDays.
  ///
  /// In en, this message translates to:
  /// **'Tasks due on that day (year-month-day), before or after it, or between two days (2026-12-01..2026-12-31). A due: term lists tasks even without is:task.'**
  String get queryGuideDueDays;

  /// No description provided for @queryGuideIsBlock.
  ///
  /// In en, this message translates to:
  /// **'The matching blocks themselves rather than their notes. It needs a word, a phrase or a tag.'**
  String get queryGuideIsBlock;

  /// No description provided for @queryGuideIn.
  ///
  /// In en, this message translates to:
  /// **'Notes in this folder and in its subfolders. Quotes are needed when the name has spaces.'**
  String get queryGuideIn;

  /// No description provided for @queryGuideInRoot.
  ///
  /// In en, this message translates to:
  /// **'Notes outside any folder.'**
  String get queryGuideInRoot;

  /// No description provided for @queryGuideLastDays.
  ///
  /// In en, this message translates to:
  /// **'Created, or last changed, today or in the days before: 30d is the last 30 days.'**
  String get queryGuideLastDays;

  /// No description provided for @queryGuideOnDay.
  ///
  /// In en, this message translates to:
  /// **'On that day (year-month-day).'**
  String get queryGuideOnDay;

  /// No description provided for @queryGuideDayRange.
  ///
  /// In en, this message translates to:
  /// **'After or before a day (>, >=, <, <=), or between two days; * leaves an end open.'**
  String get queryGuideDayRange;

  /// No description provided for @queryGuideSort.
  ///
  /// In en, this message translates to:
  /// **'The order of the list: dates newest first, titles from A to Z. Add -asc or -desc to turn it (sort:due-desc). sort:due needs tasks.'**
  String get queryGuideSort;

  /// No description provided for @queryGuideLimit.
  ///
  /// In en, this message translates to:
  /// **'At most this many results.'**
  String get queryGuideLimit;

  /// No description provided for @queryGuideView.
  ///
  /// In en, this message translates to:
  /// **'A board: columns of cards. Dragging a card to another column changes its note (the property, the tag, the state or the date). view:list is the default.'**
  String get queryGuideView;

  /// No description provided for @queryGuideGroupBy.
  ///
  /// In en, this message translates to:
  /// **'The columns of a board: one per value of a property, or one per tag nested in a tag (#project/…).'**
  String get queryGuideGroupBy;

  /// No description provided for @queryGuideGroupTasks.
  ///
  /// In en, this message translates to:
  /// **'For tasks: to do and done (the default of a board of tasks), or overdue, today, this week, later and no date.'**
  String get queryGuideGroupTasks;

  /// No description provided for @queryGuideShow.
  ///
  /// In en, this message translates to:
  /// **'Up to three values written on each card of a board: properties, created, modified, due.'**
  String get queryGuideShow;

  /// No description provided for @queryHelpExamples.
  ///
  /// In en, this message translates to:
  /// **'Examples (tap to use)'**
  String get queryHelpExamples;

  /// No description provided for @queryExampleWeek.
  ///
  /// In en, this message translates to:
  /// **'tasks to do this week'**
  String get queryExampleWeek;

  /// No description provided for @queryExampleRoot.
  ///
  /// In en, this message translates to:
  /// **'the notes in no folder, latest changes first'**
  String get queryExampleRoot;

  /// No description provided for @queryExampleIdeas.
  ///
  /// In en, this message translates to:
  /// **'ideas that are not archived'**
  String get queryExampleIdeas;

  /// No description provided for @queryExampleEither.
  ///
  /// In en, this message translates to:
  /// **'books or articles'**
  String get queryExampleEither;

  /// No description provided for @queryExampleRecent.
  ///
  /// In en, this message translates to:
  /// **'notes changed in the last 7 days'**
  String get queryExampleRecent;

  /// No description provided for @queryExampleBoard.
  ///
  /// In en, this message translates to:
  /// **'a board of the projects by status'**
  String get queryExampleBoard;

  /// No description provided for @queryHintCreated.
  ///
  /// In en, this message translates to:
  /// **'created on, before, after, in the last days'**
  String get queryHintCreated;

  /// No description provided for @queryHintModified.
  ///
  /// In en, this message translates to:
  /// **'changed on, before, after, in the last days'**
  String get queryHintModified;

  /// No description provided for @queryHintSort.
  ///
  /// In en, this message translates to:
  /// **'order of the list'**
  String get queryHintSort;

  /// No description provided for @queryHintLimit.
  ///
  /// In en, this message translates to:
  /// **'how many at most'**
  String get queryHintLimit;

  /// No description provided for @queryHintProperty.
  ///
  /// In en, this message translates to:
  /// **'property'**
  String get queryHintProperty;

  /// No description provided for @queryHintView.
  ///
  /// In en, this message translates to:
  /// **'list or board'**
  String get queryHintView;

  /// No description provided for @queryHintGroup.
  ///
  /// In en, this message translates to:
  /// **'the columns of a board'**
  String get queryHintGroup;

  /// No description provided for @queryHintShow.
  ///
  /// In en, this message translates to:
  /// **'what the cards of a board show'**
  String get queryHintShow;

  /// No description provided for @boardNoValue.
  ///
  /// In en, this message translates to:
  /// **'No value'**
  String get boardNoValue;

  /// No description provided for @boardNoTag.
  ///
  /// In en, this message translates to:
  /// **'No tag'**
  String get boardNoTag;

  /// No description provided for @boardToDo.
  ///
  /// In en, this message translates to:
  /// **'To do'**
  String get boardToDo;

  /// No description provided for @boardDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get boardDone;

  /// No description provided for @boardOverdue.
  ///
  /// In en, this message translates to:
  /// **'Overdue'**
  String get boardOverdue;

  /// No description provided for @boardToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get boardToday;

  /// No description provided for @boardThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get boardThisWeek;

  /// No description provided for @boardLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get boardLater;

  /// No description provided for @boardNoDate.
  ///
  /// In en, this message translates to:
  /// **'No date'**
  String get boardNoDate;

  /// No description provided for @boardMoved.
  ///
  /// In en, this message translates to:
  /// **'Moved to {column}'**
  String boardMoved(String column);

  /// No description provided for @boardMoveFailed.
  ///
  /// In en, this message translates to:
  /// **'The card could not be moved.'**
  String get boardMoveFailed;

  /// No description provided for @boardUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get boardUndo;

  /// No description provided for @boardUndone.
  ///
  /// In en, this message translates to:
  /// **'Move undone'**
  String get boardUndone;

  /// No description provided for @boardEmptyColumn.
  ///
  /// In en, this message translates to:
  /// **'Drop a card here'**
  String get boardEmptyColumn;

  /// No description provided for @boardMore.
  ///
  /// In en, this message translates to:
  /// **'{count} more'**
  String boardMore(int count);

  /// No description provided for @calendarTitle.
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get calendarTitle;

  /// No description provided for @calendarToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get calendarToday;

  /// No description provided for @calendarPrevious.
  ///
  /// In en, this message translates to:
  /// **'Previous month'**
  String get calendarPrevious;

  /// No description provided for @calendarNext.
  ///
  /// In en, this message translates to:
  /// **'Next month'**
  String get calendarNext;

  /// No description provided for @calendarPreviousWeek.
  ///
  /// In en, this message translates to:
  /// **'Previous week'**
  String get calendarPreviousWeek;

  /// No description provided for @calendarNextWeek.
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get calendarNextWeek;

  /// No description provided for @calendarWeekView.
  ///
  /// In en, this message translates to:
  /// **'Show a week'**
  String get calendarWeekView;

  /// No description provided for @calendarMonthView.
  ///
  /// In en, this message translates to:
  /// **'Show the month'**
  String get calendarMonthView;

  /// No description provided for @calendarDailyNote.
  ///
  /// In en, this message translates to:
  /// **'Daily note'**
  String get calendarDailyNote;

  /// No description provided for @calendarWriteDaily.
  ///
  /// In en, this message translates to:
  /// **'Write the note of this day'**
  String get calendarWriteDaily;

  /// No description provided for @calendarTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks due'**
  String get calendarTasks;

  /// No description provided for @calendarDated.
  ///
  /// In en, this message translates to:
  /// **'Dated this day'**
  String get calendarDated;

  /// No description provided for @calendarCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get calendarCreated;

  /// No description provided for @calendarModified.
  ///
  /// In en, this message translates to:
  /// **'Modified'**
  String get calendarModified;

  /// No description provided for @calendarNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing on this day.'**
  String get calendarNothing;

  /// No description provided for @calendarTasksDue.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 task due} other{{count} tasks due}}'**
  String calendarTasksDue(int count);

  /// No description provided for @calendarShow.
  ///
  /// In en, this message translates to:
  /// **'Show the calendar'**
  String get calendarShow;

  /// No description provided for @calendarShowHint.
  ///
  /// In en, this message translates to:
  /// **'Turned off, the calendar leaves the menus and the bar.'**
  String get calendarShowHint;

  /// No description provided for @calendarDateKey.
  ///
  /// In en, this message translates to:
  /// **'Property that dates a note'**
  String get calendarDateKey;

  /// No description provided for @calendarDateKeyHint.
  ///
  /// In en, this message translates to:
  /// **'A note with {key}:2026-12-24 shows on that day.'**
  String calendarDateKeyHint(String key);

  /// No description provided for @calendarDateKeyInvalid.
  ///
  /// In en, this message translates to:
  /// **'One word, without spaces, colons or #.'**
  String get calendarDateKeyInvalid;

  /// No description provided for @calendarOpenDay.
  ///
  /// In en, this message translates to:
  /// **'This day in the calendar'**
  String get calendarOpenDay;

  /// No description provided for @todoViewTooltip.
  ///
  /// In en, this message translates to:
  /// **'Ticked tasks'**
  String get todoViewTooltip;

  /// No description provided for @todoHideDone.
  ///
  /// In en, this message translates to:
  /// **'Hide ticked tasks ({count})'**
  String todoHideDone(int count);

  /// No description provided for @todoDoneLast.
  ///
  /// In en, this message translates to:
  /// **'Move ticked tasks to the bottom'**
  String get todoDoneLast;

  /// No description provided for @todoHiddenCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 ticked task hidden} other{{count} ticked tasks hidden}}'**
  String todoHiddenCount(int count);

  /// No description provided for @mediaInsertText.
  ///
  /// In en, this message translates to:
  /// **'Insert the text'**
  String get mediaInsertText;

  /// No description provided for @mediaTextNone.
  ///
  /// In en, this message translates to:
  /// **'No text found in this file'**
  String get mediaTextNone;

  /// No description provided for @mediaInsertTextMany.
  ///
  /// In en, this message translates to:
  /// **'This text makes {count} paragraphs. Insert them all in the note?'**
  String mediaInsertTextMany(int count);

  /// No description provided for @settingsGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsGeneral;

  /// No description provided for @settingsJournal.
  ///
  /// In en, this message translates to:
  /// **'Journal and calendar'**
  String get settingsJournal;

  /// No description provided for @settingsWriting.
  ///
  /// In en, this message translates to:
  /// **'Writing'**
  String get settingsWriting;

  /// No description provided for @settingsData.
  ///
  /// In en, this message translates to:
  /// **'Backup and data'**
  String get settingsData;

  /// No description provided for @settingsSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get settingsSecurity;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'Help and about'**
  String get settingsAbout;

  /// No description provided for @settingsTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get settingsTheme;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLightName.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLightName;

  /// No description provided for @themeDarkName.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDarkName;

  /// No description provided for @settingsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search the settings'**
  String get settingsSearchHint;

  /// No description provided for @settingsNoMatch.
  ///
  /// In en, this message translates to:
  /// **'No setting matches'**
  String get settingsNoMatch;

  /// No description provided for @settingsOn.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get settingsOn;

  /// No description provided for @settingsOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get settingsOff;

  /// No description provided for @settingsLockOn.
  ///
  /// In en, this message translates to:
  /// **'Locked by a code'**
  String get settingsLockOn;

  /// No description provided for @settingsLockOff.
  ///
  /// In en, this message translates to:
  /// **'No lock'**
  String get settingsLockOff;

  /// No description provided for @settingsDevices.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No device paired} =1{1 device paired} other{{count} devices paired}}'**
  String settingsDevices(int count);

  /// No description provided for @settingsLicence.
  ///
  /// In en, this message translates to:
  /// **'Licence: AGPL-3.0-or-later'**
  String get settingsLicence;

  /// No description provided for @settingsNotices.
  ///
  /// In en, this message translates to:
  /// **'Open source licences'**
  String get settingsNotices;

  /// No description provided for @settingsPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get settingsPrivacy;

  /// No description provided for @settingsSource.
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get settingsSource;

  /// No description provided for @settingsVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsVersion;

  /// No description provided for @settingsVersionUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get settingsVersionUnknown;

  /// No description provided for @settingsKeywordsGeneral.
  ///
  /// In en, this message translates to:
  /// **'language, theme, dark, light, appearance, colours, night mode'**
  String get settingsKeywordsGeneral;

  /// No description provided for @settingsKeywordsJournal.
  ///
  /// In en, this message translates to:
  /// **'daily note, journal, date, title format, template, calendar, week'**
  String get settingsKeywordsJournal;

  /// No description provided for @settingsKeywordsWriting.
  ///
  /// In en, this message translates to:
  /// **'spell check, spelling, dictionary, mistakes'**
  String get settingsKeywordsWriting;

  /// No description provided for @settingsKeywordsSemantic.
  ///
  /// In en, this message translates to:
  /// **'semantic search, meaning, AI, model, related notes, embeddings'**
  String get settingsKeywordsSemantic;

  /// No description provided for @settingsKeywordsVoice.
  ///
  /// In en, this message translates to:
  /// **'voice, dictation, transcription, microphone, speech model, transcribepsy'**
  String get settingsKeywordsVoice;

  /// No description provided for @settingsKeywordsSync.
  ///
  /// In en, this message translates to:
  /// **'sync, devices, pairing, phone, computer'**
  String get settingsKeywordsSync;

  /// No description provided for @settingsKeywordsData.
  ///
  /// In en, this message translates to:
  /// **'backup, restore, export, import, Markdown, archive, web page, link, capture, clipper'**
  String get settingsKeywordsData;

  /// No description provided for @settingsKeywordsSecurity.
  ///
  /// In en, this message translates to:
  /// **'lock, code, password, biometrics, fingerprint, privacy'**
  String get settingsKeywordsSecurity;

  /// No description provided for @settingsKeywordsCapture.
  ///
  /// In en, this message translates to:
  /// **'global shortcut, hotkey, tray, capture'**
  String get settingsKeywordsCapture;

  /// No description provided for @settingsKeywordsAbout.
  ///
  /// In en, this message translates to:
  /// **'help, query syntax, query, keyboard shortcuts, licence, privacy, source, about, version, release, build'**
  String get settingsKeywordsAbout;

  /// No description provided for @tabNotes.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get tabNotes;

  /// No description provided for @tabToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get tabToday;

  /// No description provided for @settingsWaiting.
  ///
  /// In en, this message translates to:
  /// **'Something in the settings waits for you'**
  String get settingsWaiting;

  /// No description provided for @whatsNewTitle.
  ///
  /// In en, this message translates to:
  /// **'What\'s new in Cephal {version}'**
  String whatsNewTitle(String version);

  /// No description provided for @whatsNewClose.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get whatsNewClose;

  /// No description provided for @whatsNewMenu.
  ///
  /// In en, this message translates to:
  /// **'What\'s new, version by version'**
  String get whatsNewMenu;

  /// No description provided for @whatsNewHistory.
  ///
  /// In en, this message translates to:
  /// **'Every version'**
  String get whatsNewHistory;

  /// No description provided for @whatsNewInstalled.
  ///
  /// In en, this message translates to:
  /// **'installed'**
  String get whatsNewInstalled;

  /// No description provided for @webCaptureReading.
  ///
  /// In en, this message translates to:
  /// **'Reading the page…'**
  String get webCaptureReading;

  /// No description provided for @webCaptureFailed.
  ///
  /// In en, this message translates to:
  /// **'The page could not be read: {reason}'**
  String webCaptureFailed(String reason);

  /// No description provided for @webCaptureKeptAsLink.
  ///
  /// In en, this message translates to:
  /// **'The page could not be read ({reason}): kept as a link'**
  String webCaptureKeptAsLink(String reason);

  /// No description provided for @webCaptureNoAnswer.
  ///
  /// In en, this message translates to:
  /// **'the site did not answer'**
  String get webCaptureNoAnswer;

  /// No description provided for @webCaptureRefused.
  ///
  /// In en, this message translates to:
  /// **'the site refused (error {code})'**
  String webCaptureRefused(String code);

  /// No description provided for @webCaptureNotPage.
  ///
  /// In en, this message translates to:
  /// **'it is not a web page'**
  String get webCaptureNotPage;

  /// No description provided for @webCaptureTooBig.
  ///
  /// In en, this message translates to:
  /// **'it is too big'**
  String get webCaptureTooBig;

  /// No description provided for @webCaptureSetting.
  ///
  /// In en, this message translates to:
  /// **'Keep the text of shared pages'**
  String get webCaptureSetting;

  /// No description provided for @webCaptureSettingHint.
  ///
  /// In en, this message translates to:
  /// **'A link shared from another app becomes a note with the page\'s text, readable offline. Off, it stays a link.'**
  String get webCaptureSettingHint;

  /// No description provided for @derivedTranscript.
  ///
  /// In en, this message translates to:
  /// **'Transcript'**
  String get derivedTranscript;

  /// No description provided for @derivedPageText.
  ///
  /// In en, this message translates to:
  /// **'Page text'**
  String get derivedPageText;

  /// No description provided for @derivedImageText.
  ///
  /// In en, this message translates to:
  /// **'Image text'**
  String get derivedImageText;

  /// No description provided for @transcribe.
  ///
  /// In en, this message translates to:
  /// **'Transcribe'**
  String get transcribe;

  /// No description provided for @transcribeWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for its turn…'**
  String get transcribeWaiting;

  /// No description provided for @transcribeNothingHeard.
  ///
  /// In en, this message translates to:
  /// **'Nothing was heard in this recording.'**
  String get transcribeNothingHeard;

  /// No description provided for @pageTextAdd.
  ///
  /// In en, this message translates to:
  /// **'Add the page text'**
  String get pageTextAdd;

  /// No description provided for @imageTextAdd.
  ///
  /// In en, this message translates to:
  /// **'Add the image text'**
  String get imageTextAdd;

  /// No description provided for @takeOutOfNote.
  ///
  /// In en, this message translates to:
  /// **'Take out of the note'**
  String get takeOutOfNote;

  /// No description provided for @takeOutOfNoteDone.
  ///
  /// In en, this message translates to:
  /// **'Taken out of the note, into its folder'**
  String get takeOutOfNoteDone;

  /// No description provided for @newerNoteTitle.
  ///
  /// In en, this message translates to:
  /// **'Made with a newer version of Cephal'**
  String get newerNoteTitle;

  /// No description provided for @newerNoteBody.
  ///
  /// In en, this message translates to:
  /// **'This note holds something this version of Cephal cannot show. Update Cephal on this device to edit it. Meanwhile you can read it, and nothing in it is lost.'**
  String get newerNoteBody;

  /// No description provided for @newerBlock.
  ///
  /// In en, this message translates to:
  /// **'Made with a newer version of Cephal: update the app to see it'**
  String get newerBlock;

  /// No description provided for @newerItem.
  ///
  /// In en, this message translates to:
  /// **'Item from a newer version of Cephal'**
  String get newerItem;

  /// No description provided for @newerItemOpen.
  ///
  /// In en, this message translates to:
  /// **'Update Cephal on this device to open it'**
  String get newerItemOpen;

  /// No description provided for @syncNewerVersion.
  ///
  /// In en, this message translates to:
  /// **'Another device runs a newer version of Cephal. Sync goes on; update this device to see and edit everything.'**
  String get syncNewerVersion;

  /// No description provided for @propertyKeyReserved.
  ///
  /// In en, this message translates to:
  /// **'Names starting with _ are kept for the app'**
  String get propertyKeyReserved;

  /// No description provided for @vaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get vaultTitle;

  /// No description provided for @vaultIntroTitle.
  ///
  /// In en, this message translates to:
  /// **'A vault for your passwords'**
  String get vaultIntroTitle;

  /// No description provided for @vaultIntroBody.
  ///
  /// In en, this message translates to:
  /// **'Passwords and secrets, encrypted, on your devices only.'**
  String get vaultIntroBody;

  /// No description provided for @vaultIntroOpen.
  ///
  /// In en, this message translates to:
  /// **'It opens with Face ID, your fingerprint or your phone\'s code.'**
  String get vaultIntroOpen;

  /// No description provided for @vaultIntroOpenCode.
  ///
  /// In en, this message translates to:
  /// **'It opens with a code you choose.'**
  String get vaultIntroOpenCode;

  /// No description provided for @vaultIntroSync.
  ///
  /// In en, this message translates to:
  /// **'Your paired devices can have it too, once you allow each of them.'**
  String get vaultIntroSync;

  /// No description provided for @vaultIntroSheet.
  ///
  /// In en, this message translates to:
  /// **'A recovery sheet to print opens it if you lose everything.'**
  String get vaultIntroSheet;

  /// No description provided for @vaultBeta.
  ///
  /// In en, this message translates to:
  /// **'New in this version: keep a copy of your important passwords elsewhere for now.'**
  String get vaultBeta;

  /// No description provided for @vaultCreate.
  ///
  /// In en, this message translates to:
  /// **'Create the vault'**
  String get vaultCreate;

  /// No description provided for @vaultOutdated.
  ///
  /// In en, this message translates to:
  /// **'Update Cephal first on: {devices}. Then sync them with this device.'**
  String vaultOutdated(String devices);

  /// No description provided for @vaultNoKeyring.
  ///
  /// In en, this message translates to:
  /// **'This computer has no open keyring, the place where the system keeps secrets. Cephal does not put the key of the vault anywhere else. Open or install one (GNOME Keyring, KWallet), then try again.'**
  String get vaultNoKeyring;

  /// No description provided for @vaultReason.
  ///
  /// In en, this message translates to:
  /// **'Open the vault of Cephal'**
  String get vaultReason;

  /// No description provided for @vaultCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a code'**
  String get vaultCodeTitle;

  /// No description provided for @vaultCodeHint.
  ///
  /// In en, this message translates to:
  /// **'At least 6 characters: digits, or a word. It opens the vault on this device only.'**
  String get vaultCodeHint;

  /// No description provided for @vaultCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get vaultCode;

  /// No description provided for @vaultCodeAgain.
  ///
  /// In en, this message translates to:
  /// **'The same code again'**
  String get vaultCodeAgain;

  /// No description provided for @vaultCodeShort.
  ///
  /// In en, this message translates to:
  /// **'At least 6 characters'**
  String get vaultCodeShort;

  /// No description provided for @vaultCodeDiffers.
  ///
  /// In en, this message translates to:
  /// **'The two codes are not the same'**
  String get vaultCodeDiffers;

  /// No description provided for @vaultContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get vaultContinue;

  /// No description provided for @vaultSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Your recovery sheet'**
  String get vaultSheetTitle;

  /// No description provided for @vaultSheetBody.
  ///
  /// In en, this message translates to:
  /// **'If you lose all your devices, this key opens the vault from a backup. Nobody can give you another. Print it or copy it by hand, and put it away.'**
  String get vaultSheetBody;

  /// No description provided for @vaultSheetSave.
  ///
  /// In en, this message translates to:
  /// **'Save the sheet to print it (PDF)'**
  String get vaultSheetSave;

  /// No description provided for @vaultSheetSaved.
  ///
  /// In en, this message translates to:
  /// **'Sheet saved. Once printed, delete the file.'**
  String get vaultSheetSaved;

  /// No description provided for @vaultSheetSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'The sheet could not be saved'**
  String get vaultSheetSaveFailed;

  /// No description provided for @vaultSheetFile.
  ///
  /// In en, this message translates to:
  /// **'Cephal recovery sheet.pdf'**
  String get vaultSheetFile;

  /// No description provided for @vaultSheetDone.
  ///
  /// In en, this message translates to:
  /// **'I have it'**
  String get vaultSheetDone;

  /// No description provided for @vaultSheetLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get vaultSheetLater;

  /// No description provided for @vaultSheetCheckTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your sheet'**
  String get vaultSheetCheckTitle;

  /// No description provided for @vaultSheetCheck.
  ///
  /// In en, this message translates to:
  /// **'Type group {number} of the key.'**
  String vaultSheetCheck(int number);

  /// No description provided for @vaultSheetCheckWrong.
  ///
  /// In en, this message translates to:
  /// **'That is not what the sheet says'**
  String get vaultSheetCheckWrong;

  /// No description provided for @vaultSheetCheckBack.
  ///
  /// In en, this message translates to:
  /// **'See the key again'**
  String get vaultSheetCheckBack;

  /// No description provided for @vaultSheetReady.
  ///
  /// In en, this message translates to:
  /// **'Your vault is ready'**
  String get vaultSheetReady;

  /// No description provided for @vaultSheetMissing.
  ///
  /// In en, this message translates to:
  /// **'You have not put a recovery sheet away yet. Without it, losing your devices is losing your passwords.'**
  String get vaultSheetMissing;

  /// No description provided for @vaultSheetMake.
  ///
  /// In en, this message translates to:
  /// **'Make the sheet'**
  String get vaultSheetMake;

  /// No description provided for @vaultSheetNew.
  ///
  /// In en, this message translates to:
  /// **'New recovery sheet'**
  String get vaultSheetNew;

  /// No description provided for @vaultSheetNewHint.
  ///
  /// In en, this message translates to:
  /// **'The one before no longer opens the vault'**
  String get vaultSheetNewHint;

  /// No description provided for @vaultSheetNewConfirm.
  ///
  /// In en, this message translates to:
  /// **'Make a new sheet? The one before will no longer open the vault. A backup made until now still opens with it.'**
  String get vaultSheetNewConfirm;

  /// No description provided for @vaultPdfTitle.
  ///
  /// In en, this message translates to:
  /// **'Recovery sheet - Cephal vault'**
  String get vaultPdfTitle;

  /// No description provided for @vaultPdfBody.
  ///
  /// In en, this message translates to:
  /// **'This key opens the vault of Cephal if every device that has it is lost. Keep it in a safe place, away from your devices.'**
  String get vaultPdfBody;

  /// No description provided for @vaultPdfHow.
  ///
  /// In en, this message translates to:
  /// **'To use it: install Cephal, restore a backup or pair a device, open the vault, choose \"I have the recovery sheet\", then type the key or take a photo of this sheet. Capitals, spaces and dashes do not matter.'**
  String get vaultPdfHow;

  /// No description provided for @vaultPdfAlone.
  ///
  /// In en, this message translates to:
  /// **'The key alone is not enough: a device or a backup is needed too. But whoever has both can read everything.'**
  String get vaultPdfAlone;

  /// No description provided for @vaultPdfDate.
  ///
  /// In en, this message translates to:
  /// **'Made on {date}.'**
  String vaultPdfDate(String date);

  /// No description provided for @vaultAwayTitle.
  ///
  /// In en, this message translates to:
  /// **'Your vault is on another device'**
  String get vaultAwayTitle;

  /// No description provided for @vaultAwayBody.
  ///
  /// In en, this message translates to:
  /// **'Ask for access: you allow it on a device where the vault is open.'**
  String get vaultAwayBody;

  /// No description provided for @vaultAsk.
  ///
  /// In en, this message translates to:
  /// **'Ask for access'**
  String get vaultAsk;

  /// No description provided for @vaultAskedTitle.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your other device'**
  String get vaultAskedTitle;

  /// No description provided for @vaultAskedBody.
  ///
  /// In en, this message translates to:
  /// **'Open the vault there, both devices on the same network, and tap “Allow”.'**
  String get vaultAskedBody;

  /// No description provided for @vaultGivenTitle.
  ///
  /// In en, this message translates to:
  /// **'Access allowed'**
  String get vaultGivenTitle;

  /// No description provided for @vaultGivenBody.
  ///
  /// In en, this message translates to:
  /// **'Your other device let this one in.'**
  String get vaultGivenBody;

  /// No description provided for @vaultAccept.
  ///
  /// In en, this message translates to:
  /// **'Open on this device'**
  String get vaultAccept;

  /// No description provided for @vaultHaveSheet.
  ///
  /// In en, this message translates to:
  /// **'I have the recovery sheet'**
  String get vaultHaveSheet;

  /// No description provided for @vaultSheetEnter.
  ///
  /// In en, this message translates to:
  /// **'Type the key of the sheet'**
  String get vaultSheetEnter;

  /// No description provided for @vaultLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'The vault is locked'**
  String get vaultLockedTitle;

  /// No description provided for @vaultUnlock.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get vaultUnlock;

  /// No description provided for @vaultLock.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get vaultLock;

  /// No description provided for @vaultWrongCode.
  ///
  /// In en, this message translates to:
  /// **'Wrong code'**
  String get vaultWrongCode;

  /// No description provided for @vaultWait.
  ///
  /// In en, this message translates to:
  /// **'Too many wrong codes. Try again in {time}.'**
  String vaultWait(String time);

  /// No description provided for @vaultWrongSheet.
  ///
  /// In en, this message translates to:
  /// **'This key does not open this vault'**
  String get vaultWrongSheet;

  /// No description provided for @vaultBadSheet.
  ///
  /// In en, this message translates to:
  /// **'A letter is wrong or missing'**
  String get vaultBadSheet;

  /// No description provided for @vaultKeyLost.
  ///
  /// In en, this message translates to:
  /// **'This device no longer has the key of the vault. Ask another device for access, or use the recovery sheet.'**
  String get vaultKeyLost;

  /// No description provided for @vaultDamaged.
  ///
  /// In en, this message translates to:
  /// **'The vault cannot be read'**
  String get vaultDamaged;

  /// No description provided for @vaultNewer.
  ///
  /// In en, this message translates to:
  /// **'This vault was made by a newer version of Cephal: update this device.'**
  String get vaultNewer;

  /// No description provided for @vaultFailed.
  ///
  /// In en, this message translates to:
  /// **'It did not work'**
  String get vaultFailed;

  /// No description provided for @vaultRequest.
  ///
  /// In en, this message translates to:
  /// **'{name} asks to open the vault'**
  String vaultRequest(String name);

  /// No description provided for @vaultRequestHint.
  ///
  /// In en, this message translates to:
  /// **'Allow it only if you have it at hand and just asked.'**
  String get vaultRequestHint;

  /// No description provided for @vaultAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get vaultAllow;

  /// No description provided for @vaultRefuse.
  ///
  /// In en, this message translates to:
  /// **'Refuse'**
  String get vaultRefuse;

  /// No description provided for @vaultAllowed.
  ///
  /// In en, this message translates to:
  /// **'{name} can open the vault at the next sync'**
  String vaultAllowed(String name);

  /// No description provided for @vaultOnlyHere.
  ///
  /// In en, this message translates to:
  /// **'This vault is only on this device.'**
  String get vaultOnlyHere;

  /// No description provided for @vaultUnreadable.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 version of an item cannot be read} other{{count} versions of items cannot be read}}'**
  String vaultUnreadable(int count);

  /// No description provided for @vaultSearch.
  ///
  /// In en, this message translates to:
  /// **'Search in the vault…'**
  String get vaultSearch;

  /// No description provided for @vaultEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing in the vault yet'**
  String get vaultEmpty;

  /// No description provided for @vaultEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Add your first password with the button at the bottom right.'**
  String get vaultEmptyHint;

  /// No description provided for @vaultNoResult.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get vaultNoResult;

  /// No description provided for @vaultAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get vaultAdd;

  /// No description provided for @vaultLogin.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get vaultLogin;

  /// No description provided for @vaultLoginHint.
  ///
  /// In en, this message translates to:
  /// **'A site or an app: name, user, password'**
  String get vaultLoginHint;

  /// No description provided for @vaultNote.
  ///
  /// In en, this message translates to:
  /// **'Secure note'**
  String get vaultNote;

  /// No description provided for @vaultNoteHint.
  ///
  /// In en, this message translates to:
  /// **'A code, a licence key, anything secret'**
  String get vaultNoteHint;

  /// No description provided for @vaultFieldName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get vaultFieldName;

  /// No description provided for @vaultFieldNameMissing.
  ///
  /// In en, this message translates to:
  /// **'Give it a name'**
  String get vaultFieldNameMissing;

  /// No description provided for @vaultFieldNameHint.
  ///
  /// In en, this message translates to:
  /// **'Example: the electricity company'**
  String get vaultFieldNameHint;

  /// No description provided for @vaultFieldUser.
  ///
  /// In en, this message translates to:
  /// **'User name or e-mail'**
  String get vaultFieldUser;

  /// No description provided for @vaultFieldPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get vaultFieldPassword;

  /// No description provided for @vaultFieldSite.
  ///
  /// In en, this message translates to:
  /// **'Site'**
  String get vaultFieldSite;

  /// No description provided for @vaultFieldTotp.
  ///
  /// In en, this message translates to:
  /// **'One-time code secret'**
  String get vaultFieldTotp;

  /// No description provided for @vaultFieldTotpHint.
  ///
  /// In en, this message translates to:
  /// **'The letters the site shows under its QR code'**
  String get vaultFieldTotpHint;

  /// No description provided for @vaultFieldTotpBad.
  ///
  /// In en, this message translates to:
  /// **'This is not such a secret'**
  String get vaultFieldTotpBad;

  /// No description provided for @vaultFieldNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get vaultFieldNote;

  /// No description provided for @vaultFieldSecret.
  ///
  /// In en, this message translates to:
  /// **'Secret text'**
  String get vaultFieldSecret;

  /// No description provided for @vaultTotp.
  ///
  /// In en, this message translates to:
  /// **'One-time code'**
  String get vaultTotp;

  /// No description provided for @vaultTotpLeft.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s left'**
  String vaultTotpLeft(int seconds);

  /// No description provided for @vaultCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get vaultCopy;

  /// No description provided for @vaultCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get vaultCopied;

  /// No description provided for @vaultCopiedSecret.
  ///
  /// In en, this message translates to:
  /// **'Copied, for 30 seconds'**
  String get vaultCopiedSecret;

  /// No description provided for @vaultShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get vaultShow;

  /// No description provided for @vaultHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get vaultHide;

  /// No description provided for @vaultOpenSite.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get vaultOpenSite;

  /// No description provided for @vaultCopyPassword.
  ///
  /// In en, this message translates to:
  /// **'Copy the password'**
  String get vaultCopyPassword;

  /// No description provided for @vaultEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get vaultEdit;

  /// No description provided for @vaultSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get vaultSave;

  /// No description provided for @vaultDelete.
  ///
  /// In en, this message translates to:
  /// **'Put in the vault\'s trash'**
  String get vaultDelete;

  /// No description provided for @vaultDeleted.
  ///
  /// In en, this message translates to:
  /// **'In the vault\'s trash for 30 days'**
  String get vaultDeleted;

  /// No description provided for @vaultRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get vaultRestore;

  /// No description provided for @vaultTrash.
  ///
  /// In en, this message translates to:
  /// **'Vault\'s trash'**
  String get vaultTrash;

  /// No description provided for @vaultTrashEmpty.
  ///
  /// In en, this message translates to:
  /// **'The vault\'s trash is empty'**
  String get vaultTrashEmpty;

  /// No description provided for @vaultTrashHint.
  ///
  /// In en, this message translates to:
  /// **'Items are erased 30 days after they were deleted.'**
  String get vaultTrashHint;

  /// No description provided for @vaultHistory.
  ///
  /// In en, this message translates to:
  /// **'Older passwords'**
  String get vaultHistory;

  /// No description provided for @vaultSince.
  ///
  /// In en, this message translates to:
  /// **'since {date}'**
  String vaultSince(String date);

  /// No description provided for @vaultOther.
  ///
  /// In en, this message translates to:
  /// **'Another password was saved on {device} on {date}'**
  String vaultOther(String device, String date);

  /// No description provided for @vaultOtherUse.
  ///
  /// In en, this message translates to:
  /// **'Use it'**
  String get vaultOtherUse;

  /// No description provided for @vaultOtherKeep.
  ///
  /// In en, this message translates to:
  /// **'Keep the current one'**
  String get vaultOtherKeep;

  /// No description provided for @vaultGenerate.
  ///
  /// In en, this message translates to:
  /// **'Make a password'**
  String get vaultGenerate;

  /// No description provided for @vaultGenerateLength.
  ///
  /// In en, this message translates to:
  /// **'{count} characters'**
  String vaultGenerateLength(int count);

  /// No description provided for @vaultGenerateSymbols.
  ///
  /// In en, this message translates to:
  /// **'With symbols'**
  String get vaultGenerateSymbols;

  /// No description provided for @vaultGenerateAnother.
  ///
  /// In en, this message translates to:
  /// **'Another one'**
  String get vaultGenerateAnother;

  /// No description provided for @vaultGenerateUse.
  ///
  /// In en, this message translates to:
  /// **'Use this one'**
  String get vaultGenerateUse;

  /// No description provided for @vaultLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave without saving?'**
  String get vaultLeave;

  /// No description provided for @vaultLeaveYes.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get vaultLeaveYes;

  /// No description provided for @vaultSettings.
  ///
  /// In en, this message translates to:
  /// **'Vault settings'**
  String get vaultSettings;

  /// No description provided for @vaultChangeCode.
  ///
  /// In en, this message translates to:
  /// **'Change the code of this device'**
  String get vaultChangeCode;

  /// No description provided for @vaultUseDevice.
  ///
  /// In en, this message translates to:
  /// **'Open with Face ID or the fingerprint'**
  String get vaultUseDevice;

  /// No description provided for @vaultWayDevice.
  ///
  /// In en, this message translates to:
  /// **'This device opens the vault with Face ID, the fingerprint or its own code.'**
  String get vaultWayDevice;

  /// No description provided for @vaultWayCode.
  ///
  /// In en, this message translates to:
  /// **'This device opens the vault with a code.'**
  String get vaultWayCode;

  /// No description provided for @vaultChanged.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get vaultChanged;

  /// No description provided for @vaultTwo.
  ///
  /// In en, this message translates to:
  /// **'There are two vaults: this one, and an older one made on another device.'**
  String get vaultTwo;

  /// No description provided for @vaultTwoHint.
  ///
  /// In en, this message translates to:
  /// **'If you made both, join them to have everything in one place.'**
  String get vaultTwoHint;

  /// No description provided for @vaultJoin.
  ///
  /// In en, this message translates to:
  /// **'Join the vaults'**
  String get vaultJoin;

  /// No description provided for @vaultJoinAsked.
  ///
  /// In en, this message translates to:
  /// **'To join the two vaults, open the vault on the other device and tap \"Allow\".'**
  String get vaultJoinAsked;

  /// No description provided for @vaultJoinGiven.
  ///
  /// In en, this message translates to:
  /// **'The other device agreed: the two vaults can be joined.'**
  String get vaultJoinGiven;

  /// No description provided for @vaultOtherApart.
  ///
  /// In en, this message translates to:
  /// **'Another vault was made on another device. Open it there: it will offer to join them.'**
  String get vaultOtherApart;

  /// No description provided for @vaultJoinedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your vaults are joined'**
  String get vaultJoinedTitle;

  /// No description provided for @vaultJoinedBody.
  ///
  /// In en, this message translates to:
  /// **'The recovery sheet made on this device no longer opens everything. Keep the other device\'s, or make a new one.'**
  String get vaultJoinedBody;

  /// No description provided for @vaultJoinedKeep.
  ///
  /// In en, this message translates to:
  /// **'I have the other one'**
  String get vaultJoinedKeep;

  /// No description provided for @vaultSheetPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo of the sheet'**
  String get vaultSheetPhoto;

  /// No description provided for @vaultSheetPhotoUnread.
  ///
  /// In en, this message translates to:
  /// **'The key could not be read. Take the photo closer, or type it.'**
  String get vaultSheetPhotoUnread;

  /// No description provided for @vaultSheetPhotoCheck.
  ///
  /// In en, this message translates to:
  /// **'Check the letters read: one of them is wrong'**
  String get vaultSheetPhotoCheck;

  /// No description provided for @vaultAutoLockHour.
  ///
  /// In en, this message translates to:
  /// **'After 1 hour'**
  String get vaultAutoLockHour;

  /// No description provided for @vaultAutoLock.
  ///
  /// In en, this message translates to:
  /// **'Lock when not used'**
  String get vaultAutoLock;

  /// No description provided for @vaultAutoLockAfter.
  ///
  /// In en, this message translates to:
  /// **'{minutes, plural, =1{After 1 minute} other{After {minutes} minutes}}'**
  String vaultAutoLockAfter(int minutes);

  /// No description provided for @vaultSearchFor.
  ///
  /// In en, this message translates to:
  /// **'Search \"{query}\" in the vault'**
  String vaultSearchFor(String query);

  /// No description provided for @slashSecret.
  ///
  /// In en, this message translates to:
  /// **'Secret'**
  String get slashSecret;

  /// No description provided for @slashSecretHint.
  ///
  /// In en, this message translates to:
  /// **'A password or a code, kept in the vault'**
  String get slashSecretHint;

  /// No description provided for @secretPick.
  ///
  /// In en, this message translates to:
  /// **'Choose in the vault'**
  String get secretPick;

  /// No description provided for @secretNew.
  ///
  /// In en, this message translates to:
  /// **'New secret'**
  String get secretNew;

  /// No description provided for @secretCard.
  ///
  /// In en, this message translates to:
  /// **'Secret in the vault'**
  String get secretCard;

  /// No description provided for @secretGone.
  ///
  /// In en, this message translates to:
  /// **'This secret is no longer in the vault'**
  String get secretGone;

  /// No description provided for @secretOpen.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get secretOpen;

  /// No description provided for @secretRemoved.
  ///
  /// In en, this message translates to:
  /// **'Taken out of the note. The secret stays in the vault.'**
  String get secretRemoved;

  /// No description provided for @imageResize.
  ///
  /// In en, this message translates to:
  /// **'Drag to resize'**
  String get imageResize;

  /// No description provided for @imageSize.
  ///
  /// In en, this message translates to:
  /// **'Size of the image'**
  String get imageSize;

  /// No description provided for @imageSmall.
  ///
  /// In en, this message translates to:
  /// **'Small'**
  String get imageSmall;

  /// No description provided for @imageMedium.
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get imageMedium;

  /// No description provided for @imageLarge.
  ///
  /// In en, this message translates to:
  /// **'Large'**
  String get imageLarge;

  /// No description provided for @imageFull.
  ///
  /// In en, this message translates to:
  /// **'Full width'**
  String get imageFull;

  /// No description provided for @vaultFillTitle.
  ///
  /// In en, this message translates to:
  /// **'Fill with Cephal'**
  String get vaultFillTitle;

  /// No description provided for @vaultFillSaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Save in the vault'**
  String get vaultFillSaveTitle;

  /// No description provided for @vaultFillSaveFor.
  ///
  /// In en, this message translates to:
  /// **'Password typed for {place}'**
  String vaultFillSaveFor(String place);

  /// No description provided for @vaultFillFor.
  ///
  /// In en, this message translates to:
  /// **'For {place}'**
  String vaultFillFor(String place);

  /// No description provided for @vaultFillNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing in the vault for {place}'**
  String vaultFillNothing(String place);

  /// No description provided for @vaultFillOthers.
  ///
  /// In en, this message translates to:
  /// **'Other passwords'**
  String get vaultFillOthers;

  /// No description provided for @vaultFillLocked.
  ///
  /// In en, this message translates to:
  /// **'Open it to fill {place}.'**
  String vaultFillLocked(String place);

  /// No description provided for @vaultFillLockedSave.
  ///
  /// In en, this message translates to:
  /// **'Open it to save the password typed for {place}.'**
  String vaultFillLockedSave(String place);

  /// No description provided for @vaultFillKnown.
  ///
  /// In en, this message translates to:
  /// **'Already in the vault'**
  String get vaultFillKnown;

  /// No description provided for @vaultFillSaved.
  ///
  /// In en, this message translates to:
  /// **'{name} is in the vault'**
  String vaultFillSaved(String name);

  /// No description provided for @vaultFillUpdated.
  ///
  /// In en, this message translates to:
  /// **'{name} is up to date in the vault'**
  String vaultFillUpdated(String name);

  /// No description provided for @vaultFillChange.
  ///
  /// In en, this message translates to:
  /// **'Update “{name}”'**
  String vaultFillChange(String name);

  /// No description provided for @vaultFillNew.
  ///
  /// In en, this message translates to:
  /// **'Keep as a new one'**
  String get vaultFillNew;

  /// No description provided for @vaultFillChangeHint.
  ///
  /// In en, this message translates to:
  /// **'The one before stays in its “Older passwords”.'**
  String get vaultFillChangeHint;

  /// No description provided for @vaultFillUpdateButton.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get vaultFillUpdateButton;

  /// No description provided for @vaultFillOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Open Cephal'**
  String get vaultFillOpenApp;

  /// No description provided for @vaultFillNone.
  ///
  /// In en, this message translates to:
  /// **'There is no vault on this device yet. Make it in Cephal.'**
  String get vaultFillNone;

  /// No description provided for @vaultFillAway.
  ///
  /// In en, this message translates to:
  /// **'This device cannot open the vault yet. Ask for access in Cephal.'**
  String get vaultFillAway;

  /// No description provided for @vaultFillUpdate.
  ///
  /// In en, this message translates to:
  /// **'Open Cephal once to finish its update, then try again.'**
  String get vaultFillUpdate;

  /// No description provided for @vaultFillOtherTitle.
  ///
  /// In en, this message translates to:
  /// **'Fill “{name}” on {place}?'**
  String vaultFillOtherTitle(String name, String place);

  /// No description provided for @vaultFillOtherNone.
  ///
  /// In en, this message translates to:
  /// **'This password is not linked to any site or app yet.'**
  String get vaultFillOtherNone;

  /// No description provided for @vaultFillOtherSite.
  ///
  /// In en, this message translates to:
  /// **'This password is for {places}, and the page is {place}. A fake site can look like the real one: if this surprises you, do not fill it.'**
  String vaultFillOtherSite(String places, String place);

  /// No description provided for @vaultFillOtherApp.
  ///
  /// In en, this message translates to:
  /// **'This password is for {places}, and {place} asks for it. If this surprises you, do not fill it.'**
  String vaultFillOtherApp(String places, String place);

  /// No description provided for @vaultFillOnce.
  ///
  /// In en, this message translates to:
  /// **'Fill this time'**
  String get vaultFillOnce;

  /// No description provided for @vaultFillAlways.
  ///
  /// In en, this message translates to:
  /// **'Fill and remember'**
  String get vaultFillAlways;

  /// No description provided for @vaultFillDoubtBrowser.
  ///
  /// In en, this message translates to:
  /// **'{app} says this page is {place}, which Cephal cannot check.'**
  String vaultFillDoubtBrowser(String app, String place);

  /// No description provided for @vaultFillDoubtFrame.
  ///
  /// In en, this message translates to:
  /// **'The page is {page}, but it is {place} that asks for the password.'**
  String vaultFillDoubtFrame(String page, String place);

  /// No description provided for @vaultFillDoubtApp.
  ///
  /// In en, this message translates to:
  /// **'Cephal cannot check which app this is.'**
  String get vaultFillDoubtApp;

  /// No description provided for @vaultFieldApp.
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get vaultFieldApp;

  /// No description provided for @vaultFillSetting.
  ///
  /// In en, this message translates to:
  /// **'Fill and save passwords'**
  String get vaultFillSetting;

  /// No description provided for @vaultFillSettingOn.
  ///
  /// In en, this message translates to:
  /// **'On, in apps and sites'**
  String get vaultFillSettingOn;

  /// No description provided for @vaultFillSettingOff.
  ///
  /// In en, this message translates to:
  /// **'In apps and sites, on this phone'**
  String get vaultFillSettingOff;

  /// No description provided for @vaultFillIntroTitle.
  ///
  /// In en, this message translates to:
  /// **'Passwords without copying'**
  String get vaultFillIntroTitle;

  /// No description provided for @vaultFillIntro.
  ///
  /// In en, this message translates to:
  /// **'When you sign in, Cephal offers to save the password you typed, then fills it the next time. It stays on your devices.'**
  String get vaultFillIntro;

  /// No description provided for @vaultFillStepPhone.
  ///
  /// In en, this message translates to:
  /// **'Choose Cephal on this phone'**
  String get vaultFillStepPhone;

  /// No description provided for @vaultFillStepPhoneHint.
  ///
  /// In en, this message translates to:
  /// **'Cephal then replaces the service in use, such as Google\'s or Samsung Pass.'**
  String get vaultFillStepPhoneHint;

  /// No description provided for @vaultFillStepChrome.
  ///
  /// In en, this message translates to:
  /// **'Allow it in Chrome'**
  String get vaultFillStepChrome;

  /// No description provided for @vaultFillStepChromeHint.
  ///
  /// In en, this message translates to:
  /// **'In the page that opens, choose “Autofill using another service”. Chrome then stops offering to save passwords itself.'**
  String get vaultFillStepChromeHint;

  /// No description provided for @vaultFillStepDo.
  ///
  /// In en, this message translates to:
  /// **'Set up'**
  String get vaultFillStepDo;

  /// No description provided for @vaultFillStepDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get vaultFillStepDone;

  /// No description provided for @vaultFillReady.
  ///
  /// In en, this message translates to:
  /// **'Ready. Sign in somewhere to try it.'**
  String get vaultFillReady;

  /// No description provided for @vaultFillTurnOff.
  ///
  /// In en, this message translates to:
  /// **'Stop using Cephal'**
  String get vaultFillTurnOff;

  /// No description provided for @vaultAppForget.
  ///
  /// In en, this message translates to:
  /// **'Unlink'**
  String get vaultAppForget;

  /// No description provided for @vaultFillOfferNo.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get vaultFillOfferNo;

  /// No description provided for @vaultFillPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Autofill'**
  String get vaultFillPageTitle;

  /// No description provided for @selectionStyle.
  ///
  /// In en, this message translates to:
  /// **'Style'**
  String get selectionStyle;

  /// No description provided for @styleBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get styleBold;

  /// No description provided for @styleItalic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get styleItalic;

  /// No description provided for @styleStrike.
  ///
  /// In en, this message translates to:
  /// **'Strike'**
  String get styleStrike;

  /// No description provided for @styleHighlight.
  ///
  /// In en, this message translates to:
  /// **'Highlight'**
  String get styleHighlight;

  /// No description provided for @styleCode.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get styleCode;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'fr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'fr':
      return AppLocalizationsFr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}

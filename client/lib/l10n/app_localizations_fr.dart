// ignore_for_file: deprecated_member_use

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get appTitle => 'Cephal';

  @override
  String get notes => 'Notes';

  @override
  String get untitled => 'Sans titre';

  @override
  String get cancel => 'Annuler';

  @override
  String get delete => 'Supprimer';

  @override
  String get create => 'Créer';

  @override
  String get rename => 'Renommer';

  @override
  String get renameFile => 'Renommer le fichier';

  @override
  String get link => 'Lier';

  @override
  String get remove => 'Retirer';

  @override
  String get tags => 'Tags';

  @override
  String get back => 'Retour';

  @override
  String get clear => 'Effacer';

  @override
  String get search => 'Rechercher…';

  @override
  String removeTagFilter(String tag) {
    return 'Retirer #$tag';
  }

  @override
  String noResultsFor(String query) {
    return 'Aucun résultat pour « $query »';
  }

  @override
  String get createFolder => 'Créer un dossier';

  @override
  String get enterFolderName => 'Nom du dossier';

  @override
  String failedToCreateFolder(String error) {
    return 'Impossible de créer le dossier : $error';
  }

  @override
  String get toggleTheme => 'Changer de thème';

  @override
  String get toggleView => 'Changer d\'affichage';

  @override
  String get language => 'Langue';

  @override
  String get languageSystem => 'Langue du système';

  @override
  String get moveTo => 'Déplacer vers…';

  @override
  String movedToFolder(String folder) {
    return 'Déplacé dans « $folder »';
  }

  @override
  String get edgeZoneHint => 'Lâche pour ranger ici, ou attends pour ouvrir';

  @override
  String edgeDropHere(String folder) {
    return 'Lâche pour ranger dans « $folder »';
  }

  @override
  String get moveToTitle => 'Déplacer dans un dossier';

  @override
  String get moveToFolderOrNote => 'Déplacer dans un dossier ou une note';

  @override
  String get moveIntoNote => 'Dans une note…';

  @override
  String get moveIntoNoteHint => 'Mettre dans quelle note ?';

  @override
  String get createNoteDrop => 'Créer une note';

  @override
  String get createNoteDone => 'Note créée';

  @override
  String get newNote => 'Nouvelle note';

  @override
  String get quickNoteInbox => 'Note rapide (Inbox)';

  @override
  String get addImage => 'Ajouter une image';

  @override
  String get addPdf => 'Ajouter un PDF';

  @override
  String get zoomIn => 'Zoom +';

  @override
  String get zoomOut => 'Zoom -';

  @override
  String updatedOn(String date) {
    return 'Modifiée le $date';
  }

  @override
  String get pdfTapToOpen => 'PDF · Appuyer pour ouvrir';

  @override
  String get tapToOpen => 'Appuyer pour ouvrir';

  @override
  String get imageNotFound => 'Image introuvable';

  @override
  String get previewUnavailable => 'Aperçu indisponible';

  @override
  String get backlinks => 'Rétroliens';

  @override
  String get unlinkedMentions => 'Mentions non liées';

  @override
  String get titleAlreadyUsed => 'Titre déjà utilisé';

  @override
  String titleAlreadyUsedBody(String title) {
    return 'Une note intitulée « $title » existe déjà. Les titres de notes doivent être uniques.';
  }

  @override
  String get editTitle => 'Modifier le titre';

  @override
  String renameTo(String title) {
    return 'Renommer en « $title »';
  }

  @override
  String get enterTitle => 'Saisir le titre';

  @override
  String renameTag(String tag) {
    return 'Renommer #$tag';
  }

  @override
  String nestedTagsFollow(String tag) {
    return 'Les sous-tags (#$tag/...) suivent';
  }

  @override
  String get invalidTag => 'Lettres, chiffres, _ - et /';

  @override
  String deleteTagTitle(String tag) {
    return 'Supprimer #$tag ?';
  }

  @override
  String deleteTagBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs',
      one: '1 bloc',
    );
    return 'Le tag est retiré de $_temp0 (sous-tags compris). Les mots restent en texte simple.';
  }

  @override
  String get noTagsYet =>
      'Aucun tag pour l\'instant. Tape #idée dans une note pour en créer un.';

  @override
  String get nothingUsesTag => 'Rien n\'utilise ce tag.';

  @override
  String get noteCopiedAsMarkdown => 'Note copiée en Markdown';

  @override
  String referencedInBlocks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs',
      one: '1 bloc',
    );
    return 'Référencé dans $_temp0';
  }

  @override
  String get deleteReferencedBlockTitle => 'Supprimer un bloc référencé ?';

  @override
  String deleteReferencedBlockBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs. Ces références afficheront « Bloc supprimé ».',
      one: '1 bloc. Cette référence affichera « Bloc supprimé ».',
    );
    return 'Ce bloc est référencé dans $_temp0';
  }

  @override
  String get deleteReferencedContentTitle => 'Supprimer du contenu référencé ?';

  @override
  String deleteReferencedContentBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count blocs ailleurs. Ces références afficheront « Bloc supprimé ».',
      one: '1 bloc ailleurs. Cette référence affichera « Bloc supprimé ».',
    );
    return 'Des blocs de cet élément sont référencés dans $_temp0';
  }

  @override
  String get noteNotFound => 'Note introuvable';

  @override
  String noteNotFoundBody(String title) {
    return 'Aucune note ne s\'intitule « $title ». La créer ?';
  }

  @override
  String get removeReference => 'Retirer la référence';

  @override
  String get reference => 'Référence';

  @override
  String get thisNote => 'Cette note';

  @override
  String get deletedBlock => 'Bloc supprimé';

  @override
  String get noNotesFound => 'Aucune note trouvée';

  @override
  String get typeToSearchBlocks => 'Tape pour chercher des blocs';

  @override
  String get noBlocksFound => 'Aucun bloc trouvé';

  @override
  String get heading1 => 'Titre 1';

  @override
  String get heading2 => 'Titre 2';

  @override
  String get heading3 => 'Titre 3';

  @override
  String get slashText => 'Texte';

  @override
  String get slashTextHint => 'Paragraphe simple';

  @override
  String get slashH1Hint => 'Grand titre de section';

  @override
  String get slashH2Hint => 'Titre de section moyen';

  @override
  String get slashH3Hint => 'Petit titre de section';

  @override
  String get slashBulleted => 'Liste à puces';

  @override
  String get slashBulletedHint => 'Un élément de liste avec une puce';

  @override
  String get slashNumbered => 'Liste numérotée';

  @override
  String get slashNumberedHint => 'Un élément de liste avec un numéro';

  @override
  String get slashQuote => 'Citation';

  @override
  String get slashQuoteHint => 'Mettre un passage en retrait';

  @override
  String get slashCode => 'Code';

  @override
  String get slashCodeHint => 'Bloc monospace, Entrée ajoute une ligne';

  @override
  String get slashImage => 'Image';

  @override
  String get slashImageHint => 'Insérer une image depuis un fichier';

  @override
  String get slashPdf => 'PDF';

  @override
  String get slashPdfHint => 'Insérer un PDF depuis un fichier';

  @override
  String get nothingToSave => 'Rien à enregistrer dans ce partage';

  @override
  String savedToInbox(int saved, String inbox, int skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '$saved éléments enregistrés',
      one: '1 élément enregistré',
    );
    String _temp1 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ' ($skipped non pris en charge ignorés)',
      one: ' (1 non pris en charge ignoré)',
      zero: '',
    );
    return '$_temp0 dans $inbox$_temp1';
  }

  @override
  String get welcomeTitle => 'Bienvenue dans Cephal';

  @override
  String get linkingTitle => 'Relier et organiser';

  @override
  String get gettingStarted => 'Premiers pas';

  @override
  String get inbox => 'Inbox';

  @override
  String get dataChoiceTitle => 'Quelles notes Cephal doit-il ouvrir ?';

  @override
  String dataChoiceBody(String folder) {
    return 'Plusieurs ensembles de notes ont été trouvés sur cet ordinateur. Cephal garde désormais vos notes dans un seul dossier : $folder. Rien n’est supprimé ni écrasé : les ensembles non choisis restent où ils sont, et des notes remplacées dans ce dossier sont renommées à côté (data-before-…).';
  }

  @override
  String get dataChoiceCurrent => 'Notes du dossier de Cephal';

  @override
  String get dataChoiceFound => 'Notes trouvées dans un autre dossier';

  @override
  String dataChoiceDetails(int notes, int attachments) {
    String _temp0 = intl.Intl.pluralLogic(
      notes,
      locale: localeName,
      other: '$notes notes',
      one: '1 note',
      zero: 'Aucune note',
    );
    String _temp1 = intl.Intl.pluralLogic(
      attachments,
      locale: localeName,
      other: '$attachments pièces jointes',
      one: '1 pièce jointe',
      zero: 'aucune pièce jointe',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String dataChoiceLastChange(String date) {
    return 'Dernière modification : $date';
  }

  @override
  String get dataChoiceUnreadable => 'Impossible de lire cette base';

  @override
  String get dataChoiceUse => 'Utiliser ces notes';

  @override
  String get dataMoveFailedTitle => 'Vos notes n’ont pas pu être déplacées';

  @override
  String dataMoveFailedBody(String folder) {
    return 'Cephal les ouvre là où elles sont, dans $folder, et réessaiera au prochain démarrage.';
  }

  @override
  String get dataMoveFailedContinue => 'Continuer';

  @override
  String get backupMenu => 'Sauvegarde, import et export';

  @override
  String get importMarkdown => 'Importer des fichiers Markdown…';

  @override
  String get exportEverything => 'Tout exporter en Markdown…';

  @override
  String get exportTooltip => 'Exporter en Markdown';

  @override
  String get exportDialogTitle => 'Exporter en Markdown';

  @override
  String exportDone(int notes) {
    String _temp0 = intl.Intl.pluralLogic(
      notes,
      locale: localeName,
      other: '$notes notes exportées',
      one: '1 note exportée',
      zero: 'Exporté',
    );
    return '$_temp0';
  }

  @override
  String get exportFailed => 'L\'export a échoué';

  @override
  String get backupCreate => 'Tout sauvegarder…';

  @override
  String get backupRestore => 'Restaurer une sauvegarde…';

  @override
  String get backupSaveDialogTitle => 'Enregistrer la sauvegarde';

  @override
  String backupDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pièces jointes',
      one: '1 pièce jointe',
      zero: 'aucune pièce jointe',
    );
    return 'Sauvegarde enregistrée ($_temp0)';
  }

  @override
  String get backupFailed => 'La sauvegarde a échoué';

  @override
  String get restoreConfirmTitle => 'Restaurer une sauvegarde ?';

  @override
  String get restoreConfirmBody =>
      'Toutes vos notes et pièces jointes seront remplacées par le contenu de la sauvegarde. C\'est irréversible : faites d\'abord une sauvegarde si vous voulez garder l\'existant.';

  @override
  String get restoreAction => 'Restaurer';

  @override
  String get restoreDone => 'Sauvegarde restaurée';

  @override
  String get restoreDoneFromTree =>
      'Sauvegarde restaurée depuis cephal.json (la base de données de l\'archive était inutilisable)';

  @override
  String importDone(int notes, int folders, int skipped) {
    String _temp0 = intl.Intl.pluralLogic(
      notes,
      locale: localeName,
      other: '$notes notes importées',
      one: '1 note importée',
      zero: 'Rien n\'a été importé',
    );
    String _temp1 = intl.Intl.pluralLogic(
      folders,
      locale: localeName,
      other: ' dans $folders nouveaux dossiers',
      one: ' dans 1 nouveau dossier',
      zero: '',
    );
    String _temp2 = intl.Intl.pluralLogic(
      skipped,
      locale: localeName,
      other: ' ($skipped fichiers non Markdown ignorés)',
      one: ' (1 fichier non Markdown ignoré)',
      zero: '',
    );
    return '$_temp0$_temp1$_temp2';
  }

  @override
  String get importFailed => 'L\'import a échoué';

  @override
  String get restoreNotABackup => 'Ce fichier n\'est pas une sauvegarde Cephal';

  @override
  String get restoreTooNew =>
      'Cette sauvegarde vient d\'une version plus récente de Cephal';

  @override
  String get restoreCorrupt =>
      'La base de données de cette sauvegarde est endommagée';

  @override
  String get restoreFailed =>
      'La restauration a échoué, vos notes n\'ont pas été modifiées';

  @override
  String get refactorMenu => 'Réorganiser';

  @override
  String get moveBlockAction => 'Déplacer le bloc vers…';

  @override
  String get promoteBlockAction => 'Transformer le bloc en note…';

  @override
  String get splitNoteAction => 'Scinder la note ici…';

  @override
  String get mergeNoteAction => 'Fusionner une note dans celle-ci…';

  @override
  String get pickNoteMoveTitle => 'Déplacer vers quelle note ?';

  @override
  String get pickNoteMergeTitle => 'Fusionner quelle note dans celle-ci ?';

  @override
  String get pickNoteEmpty => 'Aucune note trouvée';

  @override
  String get newNoteTitleLabel => 'Titre de la nouvelle note';

  @override
  String get promoteDialogTitle => 'Transformer en note';

  @override
  String get splitDialogTitle => 'Scinder la note';

  @override
  String refactorMoved(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs déplacés',
      one: '1 bloc déplacé',
    );
    return '$_temp0 vers « $title »';
  }

  @override
  String refactorCreated(int count, String title) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs',
      one: '1 bloc',
    );
    return 'Note « $title » créée avec $_temp0';
  }

  @override
  String refactorMerged(String title) {
    return '« $title » fusionnée dans cette note';
  }

  @override
  String get refactorUndo => 'Annuler';

  @override
  String get refactorUndone => 'Annulé';

  @override
  String get refactorTitleBlock =>
      'Le premier bloc est le titre de la note : il ne peut pas être déplacé.';

  @override
  String get refactorTitleTaken => 'Une note porte déjà ce titre.';

  @override
  String get refactorEmptyTitle => 'Le titre ne peut pas être vide.';

  @override
  String get refactorNothing => 'Il n\'y a rien à faire ici.';

  @override
  String get refactorFailed => 'La modification a échoué, rien n\'a été changé';

  @override
  String mergeConfirmTitle(String title) {
    return 'Fusionner « $title » ici ?';
  }

  @override
  String mergeConfirmBody(String title) {
    return 'Tous ses blocs sont ajoutés à la fin de cette note, les liens vers elle pointent ici, et la note « $title » est supprimée. Tu peux annuler juste après.';
  }

  @override
  String get mergeAction => 'Fusionner';

  @override
  String get trashTitle => 'Corbeille';

  @override
  String get trashEmpty => 'La corbeille est vide';

  @override
  String get trashEmptyHint =>
      'Les notes, dossiers, images et PDF supprimés restent ici 30 jours avant d\'être effacés.';

  @override
  String get trashRestore => 'Restaurer';

  @override
  String get trashDeleteForever => 'Supprimer définitivement';

  @override
  String get trashEmptyAction => 'Vider la corbeille';

  @override
  String get trashEmptyConfirmTitle => 'Vider la corbeille ?';

  @override
  String trashEmptyConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count éléments seront effacés',
      one: '1 élément sera effacé',
    );
    return '$_temp0 définitivement, avec les fichiers qu\'ils contiennent. Cette action est irréversible.';
  }

  @override
  String trashPurgeConfirmTitle(String title) {
    return 'Supprimer « $title » définitivement ?';
  }

  @override
  String get trashPurgeConfirmBody => 'Il ne pourra plus être restauré.';

  @override
  String get trashHome => 'Accueil';

  @override
  String trashBlockCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs',
      one: '1 bloc',
    );
    return '$_temp0';
  }

  @override
  String trashDeletedOn(String date) {
    return 'Supprimé le $date';
  }

  @override
  String trashErasedIn(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'effacé dans $days jours',
      one: 'effacé demain',
      zero: 'effacé aujourd\'hui',
    );
    return '$_temp0';
  }

  @override
  String trashRestored(String title) {
    return '« $title » restauré';
  }

  @override
  String trashRestoredRenamed(String title) {
    return 'Restauré sous « $title » : son titre était pris';
  }

  @override
  String trashRestoredInNewNote(String title) {
    return 'Sa note n\'existe plus : restauré dans la nouvelle note « $title »';
  }

  @override
  String get movedToTrash => 'Placé dans la corbeille';

  @override
  String get undo => 'Annuler';

  @override
  String get trashFailed => 'La corbeille n\'a pas pu être mise à jour';

  @override
  String get autoBackupMenu => 'Sauvegarde automatique…';

  @override
  String get autoBackupTitle => 'Sauvegarde automatique';

  @override
  String get autoBackupSwitch => 'Sauvegarder chaque jour';

  @override
  String get autoBackupSwitchHint =>
      'Une sauvegarde par jour quand l\'app est ouverte, les dernières sont conservées.';

  @override
  String get autoBackupFolder => 'Dossier des sauvegardes';

  @override
  String get autoBackupFolderDefault => 'Stockage de l\'app (par défaut)';

  @override
  String get autoBackupFolderChoose => 'Choisir…';

  @override
  String get autoBackupFolderReset => 'Revenir au dossier par défaut';

  @override
  String get autoBackupFolderNotWritable =>
      'Cephal ne peut pas écrire dans ce dossier';

  @override
  String get autoBackupKeep => 'Sauvegardes conservées';

  @override
  String autoBackupKeepCount(int count) {
    return '$count sauvegardes';
  }

  @override
  String autoBackupLast(String date) {
    return 'Dernière sauvegarde : $date';
  }

  @override
  String get autoBackupNever => 'Aucune sauvegarde pour l\'instant';

  @override
  String get autoBackupNow => 'Sauvegarder maintenant';

  @override
  String get autoBackupRunning => 'Sauvegarde en cours…';

  @override
  String get autoBackupNowDone => 'Sauvegarde faite';

  @override
  String get autoBackupFailed => 'La sauvegarde automatique a échoué';

  @override
  String autoBackupFailedDetail(String reason) {
    return 'La sauvegarde automatique a échoué : $reason';
  }

  @override
  String get autoBackupSettings => 'Réglages';

  @override
  String get dismiss => 'Fermer';

  @override
  String get autoBackupSameDevice =>
      'Les sauvegardes dans le stockage de l\'app protègent d\'une erreur, pas de la perte de l\'appareil. Choisis un autre dossier (synchronisé, disque externe) pour cela.';

  @override
  String get historyTitle => 'Historique';

  @override
  String get historyTooltip => 'Historique des versions';

  @override
  String get undoTooltip => 'Annuler (Ctrl+Z)';

  @override
  String get redoTooltip => 'Rétablir (Ctrl+Maj+Z)';

  @override
  String get historyEmpty => 'Aucune version antérieure pour l\'instant';

  @override
  String get historyEmptyHint =>
      'Une note garde ses versions antérieures 30 jours, une fois que tu l\'as modifiée.';

  @override
  String historyBlocks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs',
      one: '1 bloc',
    );
    return '$_temp0';
  }

  @override
  String get historyBeforeRestore => 'Avant une restauration';

  @override
  String historyVersionOf(String date) {
    return 'Version du $date';
  }

  @override
  String get historyNoChange =>
      'Cette version est identique à la note actuelle.';

  @override
  String get historyShowSame => 'Afficher les blocs inchangés';

  @override
  String historyHiddenSame(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count blocs inchangés masqués',
      one: '1 bloc inchangé masqué',
    );
    return '$_temp0';
  }

  @override
  String get historyThen => 'Avant';

  @override
  String get historyNow => 'Maintenant';

  @override
  String get historyChanged => 'Modifié : l\'ancien texte revient';

  @override
  String get historyComesBack => 'Revient';

  @override
  String get historyRemoved =>
      'Retiré (il reste dans la version gardée avant la restauration)';

  @override
  String get historyRestore => 'Restaurer cette version';

  @override
  String get historyRestoreConfirmTitle => 'Restaurer cette version ?';

  @override
  String historyRestoreConfirmBody(String date) {
    return 'La note revient à son état du $date. Son état actuel est d\'abord gardé dans l\'historique, tu pourras donc y revenir.';
  }

  @override
  String historyRestored(String date) {
    return 'Version du $date restaurée';
  }

  @override
  String get historyFailed =>
      'La version n\'a pas pu être restaurée, rien n\'a été changé';

  @override
  String get slashTodo => 'Tâche';

  @override
  String get slashTodoHint => 'Une case à cocher';

  @override
  String get dueSet => 'Définir une échéance…';

  @override
  String get dueRemove => 'Retirer l\'échéance';

  @override
  String get dueTimeHelp => 'Ajouter une heure ? Annuler garde la date seule';

  @override
  String get tasksTitle => 'Tâches';

  @override
  String get tasksEmpty => 'Aucune tâche ouverte';

  @override
  String get tasksEmptyHint =>
      'Écris « [ ] » au début d\'un bloc (ou / puis Tâche) pour en ajouter. Elles apparaissent toutes ici, par note.';

  @override
  String get tasksShowDone => 'Afficher les tâches cochées';

  @override
  String get tasksAllTags => 'Tous les tags';

  @override
  String get tasksTagFilter => 'Tag';

  @override
  String get tasksOverdue => 'en retard';

  @override
  String tasksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tâches',
      one: '1 tâche',
    );
    return '$_temp0';
  }

  @override
  String get reminderTitle => 'Tâche à faire';

  @override
  String get remindersSwitch => 'Me rappeler les tâches à échéance';

  @override
  String get remindersSwitchHint =>
      'Une notification à l\'heure prévue, ou à 9 h pour une date seule.';

  @override
  String get remindersDenied =>
      'Les notifications sont bloquées pour Cephal : autorise-les dans les réglages du système, puis touche ici.';

  @override
  String get remindersChannelName => 'Rappels de tâches';

  @override
  String get remindersChannelDescription =>
      'Notifications pour les échéances de tes tâches';

  @override
  String get findTooltip => 'Rechercher et remplacer';

  @override
  String get findHint => 'Rechercher dans la note';

  @override
  String get replaceHint => 'Remplacer par';

  @override
  String get findNoResults => 'Aucun résultat';

  @override
  String findCount(int current, int total) {
    return '$current sur $total';
  }

  @override
  String get findPrevious => 'Précédent (Maj+Entrée)';

  @override
  String get findNext => 'Suivant (Entrée)';

  @override
  String get findMatchCase => 'Respecter la casse';

  @override
  String get findToggleReplace => 'Remplacer';

  @override
  String get findClose => 'Fermer (Échap)';

  @override
  String get replaceOneAction => 'Remplacer';

  @override
  String get replaceAllAction => 'Tout remplacer';

  @override
  String replacedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count occurrences remplacées',
      one: '1 occurrence remplacée',
    );
    return '$_temp0';
  }

  @override
  String get historyBeforeReplace => 'Avant un « Tout remplacer »';

  @override
  String get historyBeforeSync => 'Avant une synchronisation';

  @override
  String get pin => 'Épingler en haut';

  @override
  String get pinShort => 'Épingler';

  @override
  String get unpin => 'Désépingler';

  @override
  String get pinnedSection => 'Épinglés (glisser pour réordonner)';

  @override
  String get todayNote => 'Note du jour (Ctrl/Cmd+D)';

  @override
  String get settingsMenu => 'Réglages';

  @override
  String get dailyFormatMenu => 'Titre de la note du jour…';

  @override
  String get dailyFormatTitle => 'Titre de la note du jour';

  @override
  String get dailyFormatHint =>
      'Les notes du journal déjà créées changent aussi, avec les liens vers elles. Un titre que tu as choisi toi-même reste.';

  @override
  String dailyFormatDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count notes du journal renommées',
      one: '1 note du journal renommée',
      zero: 'Titre changé pour les prochains jours',
    );
    return '$_temp0';
  }

  @override
  String get save => 'Enregistrer';

  @override
  String get propertiesTooltip => 'Alias et propriétés';

  @override
  String get propertiesNeedText =>
      'Écris d\'abord quelque chose dans la note : une note vide n\'est pas gardée.';

  @override
  String get aliasesTitle => 'Alias';

  @override
  String get aliasesHint =>
      'Autres noms de cette note : [[un alias]] est un lien vers elle.';

  @override
  String get aliasAddHint => 'Ajouter un alias';

  @override
  String get aliasAdd => 'Ajouter';

  @override
  String get aliasRemove =>
      'Retirer cet alias (ses liens ne mènent plus nulle part)';

  @override
  String get aliasRenameTitle => 'Renommer l\'alias';

  @override
  String get aliasRenameHint => 'Les liens écrits avec lui sont réécrits.';

  @override
  String get aliasEmpty => 'Un alias ne peut pas être vide.';

  @override
  String get aliasInvalid => 'Un alias ne peut pas contenir [ ou ].';

  @override
  String get aliasAlreadyThisNote =>
      'C\'est déjà le titre ou un alias de cette note.';

  @override
  String get aliasTaken => 'Une autre note a déjà ce titre ou cet alias.';

  @override
  String aliasOf(String title) {
    return 'alias de $title';
  }

  @override
  String get propertiesTitle => 'Propriétés';

  @override
  String get propertiesEmpty => 'Aucune propriété pour l\'instant.';

  @override
  String get propertyAdd => 'Ajouter une propriété';

  @override
  String get propertyEdit => 'Modifier la propriété';

  @override
  String get propertyDelete => 'Supprimer la propriété';

  @override
  String get propertyKey => 'Nom';

  @override
  String get propertyValue => 'Valeur';

  @override
  String get propertyKeyEmpty => 'Donne un nom à la propriété.';

  @override
  String get propertyKeyTaken => 'Ce nom est déjà utilisé.';

  @override
  String get newFromTemplate => 'Nouvelle note depuis un modèle';

  @override
  String get templatePickTitle => 'Nouvelle note depuis un modèle';

  @override
  String get templatesEmpty =>
      'Pas encore de modèle. Un modèle est une note du dossier Templates : écris-en un là-bas, puis choisis-le ici.';

  @override
  String get templatesOpenFolder => 'Dossier Templates';

  @override
  String templatesPlaceholders(String placeholders) {
    return 'Dans un modèle, $placeholders sont remplis.';
  }

  @override
  String get dailyTemplateMenu => 'Modèle de la note du jour…';

  @override
  String get dailyTemplateTitle => 'Modèle de la note du jour';

  @override
  String get dailyTemplateNone => 'Aucun (un paragraphe vide)';

  @override
  String get dailyTemplateHint =>
      'Utilisé pour les jours suivants ; les notes déjà créées restent telles quelles.';

  @override
  String get sidebarFold => 'Replier le menu';

  @override
  String get sidebarExpand => 'Déplier le menu';

  @override
  String get sidebarToday => 'Note du jour';

  @override
  String get sortMenu => 'Trier';

  @override
  String get sortManual => 'Ordre manuel';

  @override
  String get sortTitle => 'Titre (A à Z)';

  @override
  String get sortCreated => 'Plus récentes';

  @override
  String get sortModified => 'Dernière modification';

  @override
  String get sortManualShort => 'Manuel';

  @override
  String get sortTitleShort => 'Titre';

  @override
  String get sortCreatedShort => 'Création';

  @override
  String get sortModifiedShort => 'Modification';

  @override
  String get viewAsList => 'Affichage en liste';

  @override
  String get viewAsGrid => 'Affichage en grille';

  @override
  String get themeDark => 'Thème sombre';

  @override
  String get themeLight => 'Thème clair';

  @override
  String get breadcrumbMore => 'Autres dossiers du chemin';

  @override
  String get moreActions => 'Plus';

  @override
  String get emptyFolder => 'Rien ici pour l\'instant';

  @override
  String get emptyFolderHint =>
      'Crée une note avec le bouton en bas à droite, ou glisse ici des notes et des dossiers.';

  @override
  String get emptyFolderHintList =>
      'Écris une note avec le bouton en bas à droite. Garde le doigt dessus (ou fais un clic droit) pour un dossier, un fichier et le reste. Tu peux aussi glisser ici des notes et des dossiers.';

  @override
  String removePropertyFilter(String filter) {
    return 'Retirer le filtre $filter';
  }

  @override
  String get semanticMenu => 'Recherche sémantique…';

  @override
  String get semanticTitle => 'Recherche sémantique';

  @override
  String get semanticExplain =>
      'Trouve les notes par ce qu\'elles veulent dire, pas seulement par leurs mots, et montre les notes proches sous chaque note. Tout se passe sur cet appareil.';

  @override
  String get semanticSwitch => 'Chercher par le sens';

  @override
  String get semanticDownloadTitle => 'Télécharger le modèle ?';

  @override
  String semanticDownloadBody(String size, String host) {
    return 'La recherche sémantique a besoin d\'un modèle de langue de $size Mo (granite-embedding, d\'IBM, qui lit le français et l\'anglais), téléchargé une seule fois depuis $host. Ensuite elle marche sans réseau, et aucun texte ne quitte ton appareil.';
  }

  @override
  String get semanticDownloadAction => 'Télécharger et activer';

  @override
  String semanticModelChanged(String size) {
    return 'La recherche par le sens a un nouveau modèle, qui comprend le français comme l\'anglais. L\'ancien et son index ont été supprimés. Réactive-la pour télécharger le nouveau modèle ($size Mo).';
  }

  @override
  String semanticDownloading(int percent) {
    return 'Téléchargement du modèle… $percent %';
  }

  @override
  String get semanticDownloadFailed =>
      'Le modèle n\'a pas pu être téléchargé. Vérifie la connexion et réessaie.';

  @override
  String semanticIndexing(int done, int total) {
    return 'Lecture de tes notes : $done passages sur $total';
  }

  @override
  String semanticReady(int blocks, int notes) {
    return '$blocks passages de $notes notes sont indexés';
  }

  @override
  String get semanticOffBody =>
      'Désactivée, aucun index n\'est gardé et rien n\'est calculé.';

  @override
  String semanticDeleteModel(String size) {
    return 'Supprimer le modèle téléchargé ($size Mo)';
  }

  @override
  String get semanticResultsTitle => 'Proches par le sens';

  @override
  String semanticMatchPassage(String text) {
    return 'Passage le plus proche : $text';
  }

  @override
  String get semanticMatchTitle => 'C\'est son titre qui est le plus proche';

  @override
  String semanticSimilarity(int percent) {
    return 'Correspondance sémantique, similaire à $percent %';
  }

  @override
  String get relatedNotes => 'Notes proches';

  @override
  String get matchWords => 'Mots';

  @override
  String matchMeaning(int percent) {
    return 'Sens · $percent %';
  }

  @override
  String get matchBoth => 'Mots + sens';

  @override
  String get matchWordsTooltip => 'Trouvée par ses mots';

  @override
  String get localGraphTooltip => 'Graphe local';

  @override
  String get localGraphTitle => 'Graphe local';

  @override
  String get globalGraphTitle => 'Graphe';

  @override
  String graphDepth(int levels) {
    String _temp0 = intl.Intl.pluralLogic(
      levels,
      locale: localeName,
      other: '$levels niveaux',
      one: '1 niveau',
    );
    return '$_temp0';
  }

  @override
  String get graphLinks => 'Liens';

  @override
  String get graphReferences => 'Références';

  @override
  String get graphTags => 'Tags';

  @override
  String get graphNoLinks =>
      'Pas encore de liens : reliez cette note à d\'autres avec [[ ]], ou donnez-lui un tag.';

  @override
  String get graphOpen => 'Ouvrir';

  @override
  String get graphCentre => 'Centrer ici';

  @override
  String get graphNeighbours => 'Voisines';

  @override
  String graphConnections(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count connexions',
      one: '1 connexion',
      zero: 'Aucune connexion',
    );
    return '$_temp0';
  }

  @override
  String graphSemantics(int notes, int edges) {
    return 'Graphe de $notes notes et $edges connexions';
  }

  @override
  String get graphPreviousCentre => 'Centre précédent';

  @override
  String graphSampled(int shown, int total) {
    return 'Les $shown notes les plus liées sur $total';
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
  String get graphTimeAny => 'Toutes dates';

  @override
  String get graphTimeWeek => '7 derniers jours';

  @override
  String get graphTimeMonth => '30 derniers jours';

  @override
  String get graphTimeYear => 'Depuis un an';

  @override
  String get graphTagFilter => 'Tags';

  @override
  String get graphTagFilterTitle => 'Montrer les notes qui ont ces tags';

  @override
  String get graphEmpty => 'Aucune note ne correspond à ces filtres.';

  @override
  String get graphClearFilters => 'Effacer les filtres';

  @override
  String get graphApply => 'Appliquer';

  @override
  String get switcherHint => 'Aller à une note…';

  @override
  String get switcherRecent => 'Modifiées en dernier';

  @override
  String get switcherEmpty => 'Aucune note ne porte ce nom.';

  @override
  String switcherAlias(String alias) {
    return 'aussi $alias';
  }

  @override
  String get shortcutsTitle => 'Raccourcis clavier';

  @override
  String get shortcutsMenu => 'Raccourcis clavier';

  @override
  String get keyShift => 'Maj';

  @override
  String get keyEnter => 'Entrée';

  @override
  String get keyBackspace => 'Retour arrière en début de bloc';

  @override
  String get shortcutNewNote =>
      'Nouvelle note rapide, dans la Boîte de réception';

  @override
  String get shortcutToday => 'Note du jour';

  @override
  String get shortcutGoTo => 'Aller à une note par son nom';

  @override
  String get shortcutSearch => 'Rechercher (accueil) ou chercher dans la note';

  @override
  String get shortcutHelp => 'Cette liste';

  @override
  String get shortcutSplit => 'Couper le bloc au curseur';

  @override
  String get shortcutMerge => 'Joindre le bloc à celui du dessus';

  @override
  String get shortcutMoveBlock => 'Monter ou descendre le bloc';

  @override
  String get shortcutUndo => 'Annuler, rétablir';

  @override
  String get shortcutStyles => 'Gras, italique, code en ligne';

  @override
  String get shortcutStrikeHighlight => 'Barré, surligné';

  @override
  String get shortcutSelectAcross =>
      'Sélectionner du texte sur plusieurs blocs (aussi en glissant la souris, ou Maj+clic)';

  @override
  String get shortcutSelectAll =>
      'Sélectionner toute la note, la copier en Markdown';

  @override
  String get dropOnNoteTitle => 'Lâche sur une note pour y déplacer le bloc';

  @override
  String get dropOtherNote => 'Une autre note…';

  @override
  String get outlineTitle => 'Plan';

  @override
  String get outlineTooltip => 'Plan de la note';

  @override
  String get focusModeTooltip => 'Mode concentration (F11)';

  @override
  String get focusModeExit => 'Quitter le mode concentration (Échap)';

  @override
  String statsWords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mots',
      one: '1 mot',
      zero: '0 mot',
    );
    return '$_temp0';
  }

  @override
  String statsCharacters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count caractères',
      one: '1 caractère',
      zero: '0 caractère',
    );
    return '$_temp0';
  }

  @override
  String statsReading(int minutes) {
    return '$minutes min de lecture';
  }

  @override
  String statsSelection(String stats) {
    return 'Sélection : $stats';
  }

  @override
  String get linkPreviewOpen => 'Ouvrir';

  @override
  String get linkPreviewEmpty => 'Cette note est vide.';

  @override
  String linkPreviewHeadingMissing(String heading) {
    return 'Le titre « $heading » n\'est plus dans cette note.';
  }

  @override
  String get linkPreviewNotFound => 'Aucune note n\'a encore ce titre.';

  @override
  String linkHeadingsOf(String title) {
    return 'Titres de $title';
  }

  @override
  String get linkNoHeadings => 'Aucun titre ne correspond';

  @override
  String get shortcutFocusMode => 'Mode concentration';

  @override
  String get shortcutBackHome => 'Quitter la note pour l’écran principal';

  @override
  String get linkPreviewAction => 'Aperçu de la note';

  @override
  String get spellAddToDictionary => 'Ajouter au dictionnaire';

  @override
  String get spellCheckTitle => 'Correcteur d\'orthographe';

  @override
  String get spellCheckEnable => 'Vérifier l\'orthographe';

  @override
  String get spellCheckLanguagesHint =>
      'Un mot connu dans l\'une de ces langues est correct.';

  @override
  String get spellCheckUnavailable =>
      'Aucun correcteur ni dictionnaire n\'a été trouvé sur cet appareil.';

  @override
  String get spellCheckPersonal => 'Dictionnaire personnel';

  @override
  String get spellCheckPersonalEmpty => 'Aucun mot ajouté pour l\'instant.';

  @override
  String get spellLanguageFr => 'Français';

  @override
  String get spellLanguageEn => 'Anglais';

  @override
  String get spellLanguageDe => 'Allemand';

  @override
  String get spellLanguageEs => 'Espagnol';

  @override
  String get spellLanguageIt => 'Italien';

  @override
  String get spellLanguageMissing => 'absent de cet appareil';

  @override
  String get shortcutLinkPreview =>
      'Aperçu immédiat d\'un lien (en le survolant)';

  @override
  String get syncMenu => 'Appareils et synchronisation…';

  @override
  String get syncTitle => 'Appareils et synchronisation';

  @override
  String get syncIntro =>
      'Tes appareils gardent les mêmes notes, par le réseau local, sans serveur ni compte. Ouvre aussi cette page sur l\'autre appareil : les deux doivent être sur le même réseau.';

  @override
  String get syncThisDevice => 'Cet appareil';

  @override
  String get syncPairedDevices => 'Appareils appairés';

  @override
  String get syncNoPaired => 'Aucun appareil appairé pour l\'instant.';

  @override
  String get syncNearby => 'Appareils à proximité';

  @override
  String get syncLooking => 'Recherche d\'appareils sur ce réseau…';

  @override
  String get syncPair => 'Appairer';

  @override
  String get syncNow => 'Synchroniser maintenant';

  @override
  String syncLast(String time) {
    return 'Dernière synchronisation : $time';
  }

  @override
  String get syncNever => 'Jamais synchronisé';

  @override
  String get syncRunning => 'Synchronisation…';

  @override
  String get syncOnNetwork => 'Sur ce réseau';

  @override
  String get syncOffNetwork => 'Absent de ce réseau';

  @override
  String get syncForget => 'Oublier cet appareil';

  @override
  String syncForgetConfirm(String name) {
    return 'Oublier $name ? Les deux appareils ne se synchronisent plus jusqu\'à un nouvel appairage.';
  }

  @override
  String syncPairTitle(String name) {
    return 'Appairer avec $name';
  }

  @override
  String get syncPairCheck =>
      'Vérifie que l\'autre appareil affiche le même code, puis confirme sur les deux.';

  @override
  String get syncCodesMatch => 'Les codes correspondent';

  @override
  String get syncPairWaiting => 'En attente de l\'autre appareil…';

  @override
  String syncPairDone(String name) {
    return 'Appairé avec $name';
  }

  @override
  String get syncPairFailed => 'L\'appairage n\'a pas abouti.';

  @override
  String get syncCannotStart => 'La synchronisation n\'a pas pu démarrer';

  @override
  String get syncNoAvahi =>
      'Cephal trouve tes autres appareils grâce à Avahi, un service de Linux absent ou arrêté sur cet ordinateur. Pour l\'installer, tape ceci dans un terminal, puis réessaie :';

  @override
  String get syncRetry => 'Réessayer';

  @override
  String get syncDeniedTitle => 'Cephal n\'a pas accès au réseau local';

  @override
  String get syncDeniedIos =>
      'Sans cet accès, cet appareil ne trouve pas les autres, et les autres ne le trouvent pas. Active « Réseau local » dans les réglages de Cephal, puis reviens ici.';

  @override
  String get syncDeniedMac =>
      'Sans cet accès, ce Mac ne trouve pas les autres appareils, et les autres ne le trouvent pas. Autorise Cephal dans Réglages Système › Confidentialité et sécurité › Réseau local.';

  @override
  String get syncOpenSettings => 'Ouvrir les réglages';

  @override
  String get syncHelpTitle => 'Toujours rien ?';

  @override
  String get syncHelpPage =>
      'Ouvre cette même page dans Cephal sur l\'autre appareil, et laisse-la ouverte sur les deux.';

  @override
  String get syncHelpNetwork =>
      'Mets les deux sur le même Wi-Fi ou réseau. Un réseau invité empêche souvent les appareils de se voir.';

  @override
  String get syncHelpVpn => 'Coupe le VPN, si l\'un des deux en utilise un.';

  @override
  String get syncHelpThisIphone =>
      'Vérifie que « Réseau local » est activé dans les réglages de Cephal.';

  @override
  String get syncHelpOtherIphone =>
      'Sur un iPhone ou un iPad : Réglages › Confidentialité et sécurité › Réseau local, active Cephal.';

  @override
  String get syncHelpFirewall =>
      'Si cet ordinateur a un pare-feu, autorise Cephal.';

  @override
  String get syncRecovered => 'Blocs récupérés';

  @override
  String get attachmentWaitingForSync => 'En attente de synchronisation';

  @override
  String get lockTitle => 'Cephal est verrouillé';

  @override
  String get lockEnterCode => 'Saisis ton code';

  @override
  String get lockUnlock => 'Déverrouiller';

  @override
  String get lockWrongCode => 'Code incorrect';

  @override
  String lockWait(String time) {
    return 'Trop de codes incorrects. Réessaie dans $time.';
  }

  @override
  String get lockUseBiometrics => 'Utiliser la biométrie';

  @override
  String get lockBiometricReason => 'Déverrouiller Cephal';

  @override
  String get lockForgot => 'Code oublié ?';

  @override
  String get lockForgotTitle => 'Code oublié';

  @override
  String get lockForgotBody =>
      'Le code ne peut pas être retrouvé. Restaurer une sauvegarde rouvre l\'app : elle remplace toutes les notes de cet appareil par celles de la sauvegarde, et retire le verrouillage.';

  @override
  String get lockRestore => 'Restaurer une sauvegarde';

  @override
  String get lockMenu => 'Verrouillage';

  @override
  String get lockSwitch => 'Verrouiller avec un code';

  @override
  String get lockSwitchHint =>
      'Demandé à l\'ouverture de l\'app et à son retour';

  @override
  String get lockNotice =>
      'Le verrouillage empêche les autres de lire tes notes sur cet écran ; il ne les chiffre pas sur le disque. Un code oublié ne peut pas être retrouvé : seule la restauration d\'une sauvegarde rouvre l\'app, alors garde-en une récente.';

  @override
  String get lockChooseCode => 'Choisis un code';

  @override
  String lockCodeHint(int min, int max) {
    return '$min à $max chiffres';
  }

  @override
  String get lockCodeAgain => 'Saisis-le à nouveau';

  @override
  String get lockCodesDiffer => 'Les deux codes sont différents';

  @override
  String lockCodeInvalid(int min, int max) {
    return 'Utilise $min à $max chiffres';
  }

  @override
  String get lockCurrentCode => 'Code actuel';

  @override
  String get lockChangeCode => 'Changer le code';

  @override
  String get lockDelayTitle => 'Reverrouiller après avoir quitté l\'app';

  @override
  String get lockDelayImmediately => 'Immédiatement';

  @override
  String get lockDelayOneMinute => '1 minute';

  @override
  String get lockDelayFiveMinutes => '5 minutes';

  @override
  String get lockBiometrics => 'Déverrouiller par biométrie';

  @override
  String get lockBiometricsUnavailable => 'Pas de biométrie sur cet appareil';

  @override
  String get lockEnabled => 'Verrouillage activé';

  @override
  String get lockDisabled => 'Verrouillage désactivé';

  @override
  String get lockCodeChanged => 'Code modifié';

  @override
  String get lockNext => 'Suivant';

  @override
  String get syncStatusTitle => 'Synchro';

  @override
  String get syncStatusRunning => 'Synchronisation…';

  @override
  String syncStatusError(String devices) {
    return 'La synchro a échoué avec $devices';
  }

  @override
  String get syncStatusCannotStart => 'La synchro n\'a pas pu démarrer';

  @override
  String get syncStatusNever => 'Pas encore synchronisé';

  @override
  String get syncStatusJustNow => 'Synchronisé à l\'instant';

  @override
  String syncStatusMinutes(int n) {
    return 'Synchronisé il y a $n min';
  }

  @override
  String syncStatusHours(int n) {
    return 'Synchronisé il y a $n h';
  }

  @override
  String syncStatusOn(String date) {
    return 'Synchronisé le $date';
  }

  @override
  String get syncRenameThis => 'Renommer cet appareil';

  @override
  String get syncRenameThisHint =>
      'Le nom affiché sur les appareils que tu associeras désormais.';

  @override
  String get syncRenamePeer => 'Renommer';

  @override
  String get syncRenamePeerHint =>
      'Seulement sur cet appareil : l\'autre garde son propre nom.';

  @override
  String get syncNameLabel => 'Nom';

  @override
  String syncNameDefault(String name) {
    return 'Laisse vide pour le nom de l\'ordinateur ($name)';
  }

  @override
  String get openBeside => 'Ouvrir à côté';

  @override
  String get closePane => 'Fermer ce volet';

  @override
  String get captureMenu => 'Capture globale';

  @override
  String get captureIntro =>
      'Des raccourcis qui marchent depuis n\'importe quelle app, même quand Cephal est derrière d\'autres fenêtres ou réduit.';

  @override
  String get captureShortcut => 'Nouvelle note';

  @override
  String get captureChange => 'Modifier';

  @override
  String get captureReset => 'Par défaut';

  @override
  String get captureReady => 'Fonctionne depuis toutes les apps';

  @override
  String get captureRegistering => 'En attente du système…';

  @override
  String get captureFailed =>
      'Le système a refusé ce raccourci : une autre app l\'utilise peut-être déjà, ou ce bureau n\'a pas de raccourcis globaux (sous Wayland, il leur faut le portail GlobalShortcuts). Essaie-en un autre.';

  @override
  String get captureCommandHint =>
      'Tu peux créer le raccourci dans les réglages du système. Sous GNOME : Paramètres › Clavier › Voir et personnaliser les raccourcis › Raccourcis personnalisés, ajoute-en un avec cette commande. Elle ouvre une nouvelle note dans l\'Inbox, en démarrant Cephal au besoin.';

  @override
  String get captureCommandCopy => 'Copier la commande';

  @override
  String get captureCommandCopied => 'Commande copiée';

  @override
  String get captureRecordTitle => 'Nouveau raccourci';

  @override
  String get captureRecordHint =>
      'Appuie sur le nouveau raccourci : une touche avec Ctrl, Alt ou Super (Cmd sur macOS). Échap pour annuler.';

  @override
  String get captureTray => 'Garder Cephal dans la barre système';

  @override
  String get captureTrayHint =>
      'Quand sa fenêtre est fermée, Cephal continue de tourner : le raccourci et les rappels de tâches fonctionnent toujours. Pour quitter, passe par le menu de l\'icône.';

  @override
  String get captureTrayOpen => 'Ouvrir Cephal';

  @override
  String get captureTrayQuit => 'Quitter Cephal';

  @override
  String get captureTrayVoiceNote => 'Note vocale';

  @override
  String get captureTrayStopVoiceNote => 'Arrêter la note vocale';

  @override
  String get captureTraySavingVoiceNote => 'Enregistrement de la note vocale…';

  @override
  String get captureVoiceShortcut => 'Note vocale';

  @override
  String get captureVoiceHint =>
      'Lance une note vocale depuis n\'importe quelle app, dans une petite fenêtre qui montre la durée et ta voix. Appuie de nouveau, ou sur Entrée, pour arrêter et enregistrer ; Échap annule.';

  @override
  String get captureVoiceCommandHint =>
      'Tu peux créer ce raccourci dans les réglages du système. Sous GNOME : Paramètres › Clavier › Voir et personnaliser les raccourcis › Raccourcis personnalisés, ajoute-en un avec cette commande. Elle lance une note vocale, ou arrête celle en cours et l\'enregistre.';

  @override
  String get recorderRecording => 'Enregistrement';

  @override
  String get recorderStop => 'Arrêter et enregistrer';

  @override
  String get recorderKeys =>
      'Entrée : arrêter et enregistrer · Échap : annuler';

  @override
  String get recorderSaved => 'Enregistrée dans l\'Inbox';

  @override
  String get recorderOpen => 'Ouvrir la note';

  @override
  String get recorderDoneKeys => 'Entrée : ouvrir la note · Échap : fermer';

  @override
  String get recorderCloseKey => 'Échap : fermer';

  @override
  String get shortcutGlobalCapture =>
      'Nouvelle note depuis n\'importe quelle app';

  @override
  String get shortcutGlobalVoiceNote =>
      'Note vocale depuis n\'importe quelle app';

  @override
  String get addFile => 'Ajouter un fichier';

  @override
  String get slashFile => 'Fichier';

  @override
  String get slashFileHint => 'Joindre n\'importe quel fichier';

  @override
  String get slashVoice => 'Enregistrement vocal';

  @override
  String get slashVoiceHint => 'Enregistrer et transcrire ici';

  @override
  String get decimalSeparator => ',';

  @override
  String sizeBytes(int count) {
    return '$count o';
  }

  @override
  String sizeKilobytes(String size) {
    return '$size Ko';
  }

  @override
  String sizeMegabytes(String size) {
    return '$size Mo';
  }

  @override
  String sizeGigabytes(String size) {
    return '$size Go';
  }

  @override
  String get fileOpen => 'Ouvrir';

  @override
  String get fileOpenFailed => 'Aucune app n\'a pu ouvrir ce fichier';

  @override
  String get fileSaveCopy => 'Enregistrer une copie';

  @override
  String fileSaved(String name) {
    return '$name enregistré';
  }

  @override
  String get fileSaveFailed => 'La copie n\'a pas pu être enregistrée';

  @override
  String get fileLargeTitle => 'Ajouter un gros fichier ?';

  @override
  String fileLargeBody(String name, String size) {
    return '$name fait $size. Il sera copié dans Cephal, dans ses sauvegardes et sur chaque appareil synchronisé.';
  }

  @override
  String get fileLargeAdd => 'Ajouter';

  @override
  String get fileDropHere => 'Dépose pour joindre à cette note';

  @override
  String get attachmentMissing => 'Fichier introuvable';

  @override
  String get blockIndent => 'Imbriquer';

  @override
  String get blockOutdent => 'Remonter d\'un niveau';

  @override
  String get shortcutIndent =>
      'Imbriquer le bloc sous celui du dessus, ou l\'en sortir';

  @override
  String get blockFold => 'Replier';

  @override
  String get blockUnfold => 'Déplier';

  @override
  String get shortcutFold => 'Replier ou déplier le bloc';

  @override
  String get keySwipeRight => 'Balayage →';

  @override
  String get shortcutParentFolder =>
      'Remonter au dossier parent (liste de l\'accueil : un doigt, ou deux sur le pavé tactile)';

  @override
  String get syncErrorUnreachable =>
      'Ne répond pas : ouvre Cephal sur cet appareil, sur le même réseau Wi-Fi';

  @override
  String get syncErrorTimeout => 'N\'a pas répondu à temps : réessaie';

  @override
  String get syncErrorUnpaired =>
      'Ne reconnaît plus cet appareil : oublie-le, puis appaire-les à nouveau';

  @override
  String get syncErrorInterrupted =>
      'La connexion a été coupée pendant la synchro : elle reprendra d\'elle-même';

  @override
  String get syncErrorOther => 'La synchro a échoué';

  @override
  String get syncErrorDetail => 'détails';

  @override
  String get syncErrorClose => 'Fermer';

  @override
  String get syncErrorCopy => 'Copier';

  @override
  String get syncUpdateNeeded =>
      'Cet appareil et celui-ci n\'ont pas la même version de Cephal : mets les deux à jour pour synchroniser';

  @override
  String get voiceNote => 'Note vocale';

  @override
  String voiceNoteTitle(String when) {
    return 'Note vocale $when';
  }

  @override
  String get voiceStop => 'Arrêter';

  @override
  String get voiceClose => 'Fermer';

  @override
  String get voiceNoMicrophone =>
      'Cephal n\'a pas accès au micro. Autorise-le dans les réglages du système.';

  @override
  String get voiceRecordingFailed => 'L\'enregistrement n\'a pas pu démarrer.';

  @override
  String get voiceRecordingBroken =>
      'L\'enregistrement a échoué : rien n\'a été gardé.';

  @override
  String get voiceSaveFailed => 'La note vocale n\'a pas pu être enregistrée.';

  @override
  String voiceDownloadAsk(String mb) {
    return 'Pour écrire ce que tu as dit, Cephal a besoin d\'un modèle de parole de $mb Mo, téléchargé une fois depuis huggingface.co. L\'enregistrement et son texte restent sur cet appareil.';
  }

  @override
  String get voiceDownload => 'Télécharger';

  @override
  String get voiceWithoutText => 'Garder seulement l\'audio';

  @override
  String get voiceDownloading => 'Téléchargement du modèle de parole…';

  @override
  String get voiceDownloadFailed =>
      'Le téléchargement a échoué. Vérifie la connexion et réessaie.';

  @override
  String get voiceTranscribing => 'Écriture de ce que tu as dit…';

  @override
  String get voiceModelMenu => 'Notes vocales…';

  @override
  String get voiceModelTitle => 'Notes vocales';

  @override
  String get voiceModelExplain =>
      'Le texte d\'une note vocale est écrit sur cet appareil par un modèle de parole. Il est téléchargé une fois depuis huggingface.co ; les enregistrements et leur texte ne quittent jamais l\'appareil.';

  @override
  String voiceModelInstalled(String size) {
    return 'Le modèle de parole est sur cet appareil ($size Mo).';
  }

  @override
  String get voiceModelMissing =>
      'Le modèle de parole n\'est pas sur cet appareil : les notes vocales gardent seulement l\'enregistrement tant qu\'il n\'est pas téléchargé.';

  @override
  String get voiceModelDownloadTitle => 'Télécharger le modèle de parole ?';

  @override
  String voiceModelDownloadAction(String size) {
    return 'Télécharger le modèle ($size Mo)';
  }

  @override
  String voiceModelDownloading(int percent) {
    return 'Téléchargement du modèle de parole… $percent %';
  }

  @override
  String get voiceModelDelete => 'Supprimer le modèle';

  @override
  String get voiceTranscriptionFailed =>
      'Le texte n\'a pas pu être écrit. L\'enregistrement est gardé. Cause :';

  @override
  String get voiceRetry => 'Réessayer';

  @override
  String get dictationShow => 'Afficher l\'enregistrement';

  @override
  String get dictationHide => 'Masquer l\'enregistrement';

  @override
  String get dictate => 'Dicter';

  @override
  String get audioPlay => 'Lire';

  @override
  String get audioPause => 'Pause';

  @override
  String get audioMissing => 'L\'enregistrement manque sur cet appareil.';

  @override
  String get slashQuery => 'Requête';

  @override
  String get slashQueryHint =>
      'Une liste vivante de notes, de tâches ou de blocs';

  @override
  String get slashTable => 'Tableau';

  @override
  String get slashTableHint => 'Une grille de lignes et de colonnes';

  @override
  String get tableRowAbove => 'Insérer une ligne au-dessus';

  @override
  String get tableRowBelow => 'Insérer une ligne en dessous';

  @override
  String get tableRowUp => 'Monter la ligne';

  @override
  String get tableRowDown => 'Descendre la ligne';

  @override
  String get tableRowDelete => 'Supprimer la ligne';

  @override
  String get tableColumnLeft => 'Insérer une colonne à gauche';

  @override
  String get tableColumnRight => 'Insérer une colonne à droite';

  @override
  String get tableColumnMoveLeft => 'Déplacer la colonne à gauche';

  @override
  String get tableColumnMoveRight => 'Déplacer la colonne à droite';

  @override
  String get tableColumnDelete => 'Supprimer la colonne';

  @override
  String get tableAlignLeft => 'Aligner à gauche';

  @override
  String get tableAlignCenter => 'Centrer';

  @override
  String get tableAlignRight => 'Aligner à droite';

  @override
  String get tableDelete => 'Supprimer le tableau';

  @override
  String get tableAddRow => 'Ajouter une ligne';

  @override
  String get tableAddColumn => 'Ajouter une colonne';

  @override
  String get queryHint => 'Tapez une requête : #tag is:open due:week sort:due';

  @override
  String queryCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count résultats',
      one: '1 résultat',
      zero: 'Aucun résultat',
    );
    return '$_temp0';
  }

  @override
  String queryCountOf(int shown, int total) {
    return '$shown résultats sur $total';
  }

  @override
  String queryShowMore(int count) {
    return 'Afficher $count de plus';
  }

  @override
  String get queryFailed => 'La requête n\'a pas pu s\'exécuter.';

  @override
  String get queryErrorEmpty =>
      'Tapez une requête : des mots, des #tags, clé:valeur, is:task…';

  @override
  String get queryErrorUnclosedQuote => 'Un guillemet n\'est pas fermé.';

  @override
  String get queryErrorParentheses => 'Les parenthèses ne correspondent pas.';

  @override
  String get queryErrorEmptyGroup => 'Il n\'y a rien entre les parenthèses.';

  @override
  String get queryErrorOr => 'OR doit avoir un terme de chaque côté.';

  @override
  String queryErrorIs(String word) {
    return '$word : utilisez is:task, is:open, is:done ou is:block.';
  }

  @override
  String queryErrorDate(String word) {
    return '$word : écrivez une date 2026-12-24, >2026-12-01, 2026-12-01..2026-12-31 ou 30d.';
  }

  @override
  String queryErrorDue(String word) {
    return '$word : utilisez une date (2026-12-24, <2026-12-24, 2026-12-01..2026-12-31), today, week, overdue ou none.';
  }

  @override
  String queryErrorComparison(String word) {
    return '$word : il n\'y a rien à comparer.';
  }

  @override
  String queryErrorSort(String word) {
    return '$word : triez par title, created, modified ou due, avec -asc ou -desc.';
  }

  @override
  String get queryErrorSortDue => 'sort:due trie des tâches : ajoutez is:task.';

  @override
  String queryErrorLimit(String word) {
    return '$word : la limite est un nombre plus grand que 0.';
  }

  @override
  String queryErrorView(String word) {
    return '$word : utilisez view:list ou view:board.';
  }

  @override
  String queryErrorGroup(String word) {
    return '$word : groupez par une propriété (group:statut), par group:#tag, ou pour des tâches par group:state ou group:due.';
  }

  @override
  String get queryErrorBoardGroup =>
      'Un tableau de notes a besoin de ses colonnes : ajoutez group:statut (une propriété) ou group:#tag.';

  @override
  String get queryErrorBoardBlocks =>
      'Un tableau montre des notes ou des tâches, pas des blocs.';

  @override
  String queryErrorGroupTasks(String word) {
    return '$word groupe des tâches : ajoutez is:task.';
  }

  @override
  String queryErrorShow(String word) {
    return '$word : une carte montre trois propriétés au plus.';
  }

  @override
  String queryErrorOption(String word) {
    return '$word se place hors des parenthèses, des OR et des -.';
  }

  @override
  String queryErrorNegatedKind(String word) {
    return '$word ne peut pas être exclu.';
  }

  @override
  String get queryErrorMixed =>
      'Une requête liste des tâches ou des blocs, pas les deux.';

  @override
  String get queryErrorBlockTerm =>
      'is:block a besoin d\'un mot, d\'une expression ou d\'un #tag à chercher.';

  @override
  String addButtonTooltip(String tap, String longPress) {
    return '$tap · appui long : $longPress';
  }

  @override
  String get addButtonTitle => 'Bouton de capture';

  @override
  String get addButtonNoteHere => 'Note dans le dossier affiché';

  @override
  String get addButtonNoteInbox => 'Note dans l\'Inbox';

  @override
  String get addButtonTap => 'Appui court';

  @override
  String get addButtonLongPress => 'Appui long';

  @override
  String get addButtonLongPressMouse => 'Appui long ou clic droit';

  @override
  String get addButtonList => 'Liste d\'actions';

  @override
  String get addButtonListHint => 'S\'ouvre au-dessus du bouton';

  @override
  String get addButtonInList => 'Dans la liste';

  @override
  String get addButtonInListHint =>
      'Les nouveaux dossiers, photos, notes vocales, fichiers et notes depuis un modèle vont dans le dossier affiché.';

  @override
  String get addButtonTemplate => 'Note depuis un modèle';

  @override
  String get addButtonFile => 'Choisir un fichier';

  @override
  String get addButtonPhoto => 'Prendre une photo';

  @override
  String get addButtonChoosePhoto => 'Choisir des photos';

  @override
  String get addButtonMicrophone => 'Bouton du micro';

  @override
  String get addButtonMicrophoneHint =>
      'Au-dessus du bouton de capture : une note vocale en un appui, dans l\'Inbox';

  @override
  String photoAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos ajoutées au dossier affiché',
      one: 'Photo ajoutée au dossier affiché',
    );
    return '$_temp0';
  }

  @override
  String photosPartly(int added, int failed) {
    return '$added ajoutées, $failed n\'ont pas pu l\'être';
  }

  @override
  String get photoFailed => 'La photo n\'a pas pu être ajoutée';

  @override
  String get photoRefused =>
      'Cephal n\'a pas accès à l\'appareil photo. Autorise-le dans les réglages du système.';

  @override
  String photoRecovered(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count photos ajoutées',
      one: 'Photo ajoutée',
    );
    return '$_temp0';
  }

  @override
  String get fileAdded => 'Fichier ajouté au dossier affiché';

  @override
  String get fileAddFailed => 'Le fichier n\'a pas pu être ajouté';

  @override
  String get settingsKeywordsAddButton =>
      'bouton d\'écriture, bouton flottant, crayon, nouvelle note, nouveau dossier, créer un dossier, note rapide, Inbox, appui long, inverser, photo, appareil photo, photothèque, galerie, vocale, micro, fichier, modèle';

  @override
  String get queryHintKind => 'des tâches (task, open, done) ou des blocs';

  @override
  String get queryHintDue => 'tâches par échéance';

  @override
  String get queryHintFolder => 'un dossier et ses sous-dossiers';

  @override
  String get queryHintRoot => 'les notes hors de tout dossier';

  @override
  String get queryHelpTitle => 'Aide des requêtes';

  @override
  String get queryGuideTitle => 'Syntaxe des requêtes';

  @override
  String get queryGuideIntro =>
      'Une requête liste les notes, les tâches ou les blocs qui y correspondent, et reste à jour. Écrivez-en une dans un bloc requête : tapez / dans une note, puis Requête. La barre de recherche de l’accueil lit les mêmes mots, tags, propriétés, -, OR, parenthèses, created: et modified:.';

  @override
  String get queryGuideExamplesCopy =>
      'Exemples (touchez-en un pour le copier)';

  @override
  String get queryGuideCopied => 'Requête copiée';

  @override
  String get queryGuideBasics => 'Combiner les termes';

  @override
  String get queryGuideContent => 'Ce que contiennent les notes';

  @override
  String get queryGuideTasks => 'Tâches et blocs';

  @override
  String get queryGuidePlace => 'Où';

  @override
  String get queryGuideDates => 'Quand';

  @override
  String get queryGuideDisplay => 'Comment les résultats s’affichent';

  @override
  String get queryGuideDisplayIntro =>
      'Ces options se placent au premier niveau de la requête : ni entre parenthèses, ni après un -.';

  @override
  String get queryGuideAnd =>
      'Les notes qui contiennent les deux mots : les termes séparés par des espaces doivent tous correspondre.';

  @override
  String get queryGuidePhrase => 'Ces mots ensemble, dans cet ordre.';

  @override
  String get queryGuideOr =>
      'L’un ou l’autre. OR, en majuscules, lie plus fort qu’un espace : tea OR coffee cake se lit (tea OR coffee) et cake.';

  @override
  String get queryGuideNot =>
      'Un - devant un terme écarte ce qui y correspond.';

  @override
  String get queryGuideGroup => 'Les parenthèses regroupent des termes.';

  @override
  String get queryGuideTag =>
      'Les notes qui ont ce tag ou un tag rangé dessous (#idea/later). Un tag dans le titre vaut pour toute la note ; un tag dans un bloc vaut pour les blocs imbriqués sous lui.';

  @override
  String get queryGuideProperty =>
      'Les notes dont la propriété status contient done, majuscules ou non.';

  @override
  String get queryGuideCompare =>
      'Nombres, dates et textes se comparent avec >, >=, <, <=, ou un intervalle a..b ; * laisse un bout ouvert (10..*).';

  @override
  String get queryGuideIsTask => 'Les tâches au lieu des notes, faites ou non.';

  @override
  String get queryGuideIsOpen => 'Les tâches encore à faire, ou faites.';

  @override
  String get queryGuideDueWords =>
      'Les tâches par échéance : pour aujourd’hui ; d’aujourd’hui à six jours plus tard ; en retard et pas faites ; sans date.';

  @override
  String get queryGuideDueDays =>
      'Les tâches prévues ce jour-là (année-mois-jour), avant ou après, ou entre deux jours (2026-12-01..2026-12-31). Un terme due: liste les tâches même sans is:task.';

  @override
  String get queryGuideIsBlock =>
      'Les blocs eux-mêmes plutôt que leurs notes. Il faut un mot, une expression ou un tag.';

  @override
  String get queryGuideIn =>
      'Les notes de ce dossier et de ses sous-dossiers. Les guillemets sont nécessaires quand le nom a des espaces.';

  @override
  String get queryGuideInRoot => 'Les notes hors de tout dossier.';

  @override
  String get queryGuideLastDays =>
      'Créées, ou modifiées en dernier, aujourd’hui ou les jours d’avant : 30d, ce sont les 30 derniers jours.';

  @override
  String get queryGuideOnDay => 'Ce jour-là (année-mois-jour).';

  @override
  String get queryGuideDayRange =>
      'Après ou avant un jour (>, >=, <, <=), ou entre deux jours ; * laisse un bout ouvert.';

  @override
  String get queryGuideSort =>
      'L’ordre de la liste : les dates des plus récentes aux plus anciennes, les titres de A à Z. Ajoutez -asc ou -desc pour l’inverser (sort:due-desc). sort:due demande des tâches.';

  @override
  String get queryGuideLimit => 'Au plus ce nombre de résultats.';

  @override
  String get queryGuideView =>
      'Un tableau : des colonnes de cartes. Glisser une carte dans une autre colonne change sa note (la propriété, le tag, l’état ou la date). view:list est l’affichage par défaut.';

  @override
  String get queryGuideGroupBy =>
      'Les colonnes d’un tableau : une par valeur d’une propriété, ou une par tag rangé sous un tag (#project/…).';

  @override
  String get queryGuideGroupTasks =>
      'Pour des tâches : à faire et fait (par défaut sur un tableau de tâches), ou en retard, aujourd’hui, cette semaine, plus tard et sans date.';

  @override
  String get queryGuideShow =>
      'Jusqu’à trois valeurs écrites sur chaque carte d’un tableau : des propriétés, created, modified, due.';

  @override
  String get queryHelpExamples => 'Exemples (toucher pour les utiliser)';

  @override
  String get queryExampleWeek => 'les tâches à faire cette semaine';

  @override
  String get queryExampleRoot =>
      'les notes hors de tout dossier, les dernières modifiées d’abord';

  @override
  String get queryExampleIdeas => 'les idées non archivées';

  @override
  String get queryExampleEither => 'les livres ou les articles';

  @override
  String get queryExampleRecent => 'les notes modifiées depuis 7 jours';

  @override
  String get queryExampleBoard => 'un tableau des projets par statut';

  @override
  String get queryHintCreated => 'créé le, avant, après, ces derniers jours';

  @override
  String get queryHintModified =>
      'modifié le, avant, après, ces derniers jours';

  @override
  String get queryHintSort => 'ordre de la liste';

  @override
  String get queryHintLimit => 'combien au plus';

  @override
  String get queryHintProperty => 'propriété';

  @override
  String get queryHintView => 'liste ou tableau';

  @override
  String get queryHintGroup => 'les colonnes d\'un tableau';

  @override
  String get queryHintShow => 'ce que montrent les cartes d\'un tableau';

  @override
  String get boardNoValue => 'Sans valeur';

  @override
  String get boardNoTag => 'Sans tag';

  @override
  String get boardToDo => 'À faire';

  @override
  String get boardDone => 'Fait';

  @override
  String get boardOverdue => 'En retard';

  @override
  String get boardToday => 'Aujourd\'hui';

  @override
  String get boardThisWeek => 'Cette semaine';

  @override
  String get boardLater => 'Plus tard';

  @override
  String get boardNoDate => 'Sans date';

  @override
  String boardMoved(String column) {
    return 'Déplacée dans $column';
  }

  @override
  String get boardMoveFailed => 'La carte n\'a pas pu être déplacée.';

  @override
  String get boardUndo => 'Annuler';

  @override
  String get boardUndone => 'Déplacement annulé';

  @override
  String get boardEmptyColumn => 'Déposez une carte ici';

  @override
  String boardMore(int count) {
    return '$count de plus';
  }

  @override
  String get calendarTitle => 'Calendrier';

  @override
  String get calendarToday => 'Aujourd\'hui';

  @override
  String get calendarPrevious => 'Mois précédent';

  @override
  String get calendarNext => 'Mois suivant';

  @override
  String get calendarPreviousWeek => 'Semaine précédente';

  @override
  String get calendarNextWeek => 'Semaine suivante';

  @override
  String get calendarWeekView => 'Afficher une semaine';

  @override
  String get calendarMonthView => 'Afficher le mois';

  @override
  String get calendarDailyNote => 'Note du jour';

  @override
  String get calendarWriteDaily => 'Écrire la note de ce jour';

  @override
  String get calendarTasks => 'Tâches à faire ce jour';

  @override
  String get calendarDated => 'Datées de ce jour';

  @override
  String get calendarCreated => 'Créées';

  @override
  String get calendarModified => 'Modifiées';

  @override
  String get calendarNothing => 'Rien ce jour-là.';

  @override
  String calendarTasksDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tâches à faire',
      one: '1 tâche à faire',
    );
    return '$_temp0';
  }

  @override
  String get calendarShow => 'Afficher le calendrier';

  @override
  String get calendarShowHint =>
      'Désactivé, le calendrier quitte les menus et la barre.';

  @override
  String get calendarDateKey => 'Propriété qui date une note';

  @override
  String calendarDateKeyHint(String key) {
    return 'Une note avec $key:2026-12-24 apparaît ce jour-là.';
  }

  @override
  String get calendarDateKeyInvalid =>
      'Un seul mot, sans espace, deux-points ni #.';

  @override
  String get calendarOpenDay => 'Ce jour dans le calendrier';

  @override
  String get todoViewTooltip => 'Tâches cochées';

  @override
  String todoHideDone(int count) {
    return 'Masquer les tâches cochées ($count)';
  }

  @override
  String get todoDoneLast => 'Placer les tâches cochées en bas';

  @override
  String todoHiddenCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tâches cochées masquées',
      one: '1 tâche cochée masquée',
    );
    return '$_temp0';
  }

  @override
  String get mediaInsertText => 'Insérer le texte';

  @override
  String get mediaTextNone => 'Aucun texte trouvé dans ce fichier';

  @override
  String mediaInsertTextMany(int count) {
    return 'Ce texte fait $count paragraphes. Les insérer tous dans la note ?';
  }

  @override
  String get settingsGeneral => 'Général';

  @override
  String get settingsJournal => 'Journal et calendrier';

  @override
  String get settingsWriting => 'Écriture';

  @override
  String get settingsData => 'Sauvegarde et données';

  @override
  String get settingsSecurity => 'Sécurité';

  @override
  String get settingsAbout => 'Aide et à propos';

  @override
  String get settingsTheme => 'Thème';

  @override
  String get themeSystem => 'Système';

  @override
  String get themeLightName => 'Clair';

  @override
  String get themeDarkName => 'Sombre';

  @override
  String get settingsSearchHint => 'Chercher un réglage';

  @override
  String get settingsNoMatch => 'Aucun réglage ne correspond';

  @override
  String get settingsOn => 'Activée';

  @override
  String get settingsOff => 'Désactivée';

  @override
  String get settingsLockOn => 'Protégée par un code';

  @override
  String get settingsLockOff => 'Pas de verrouillage';

  @override
  String settingsDevices(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count appareils appairés',
      one: '1 appareil appairé',
      zero: 'Aucun appareil appairé',
    );
    return '$_temp0';
  }

  @override
  String get settingsLicence => 'Licence : AGPL-3.0 ou ultérieure';

  @override
  String get settingsNotices => 'Licences open source';

  @override
  String get settingsPrivacy => 'Politique de confidentialité';

  @override
  String get settingsSource => 'Code source';

  @override
  String get settingsVersion => 'Version';

  @override
  String get settingsVersionUnknown => 'Inconnue';

  @override
  String get settingsKeywordsGeneral =>
      'langue, thème, sombre, clair, apparence, couleurs, mode nuit';

  @override
  String get settingsKeywordsJournal =>
      'note du jour, journal, date, format du titre, modèle, calendrier, semaine';

  @override
  String get settingsKeywordsWriting =>
      'orthographe, correction, dictionnaire, fautes';

  @override
  String get settingsKeywordsSemantic =>
      'recherche sémantique, sens, IA, modèle, notes proches';

  @override
  String get settingsKeywordsVoice =>
      'voix, dictée, transcription, micro, modèle vocal, transcribepsy';

  @override
  String get settingsKeywordsSync =>
      'synchronisation, appareils, appairage, téléphone, ordinateur';

  @override
  String get settingsKeywordsData =>
      'sauvegarde, restaurer, exporter, importer, Markdown, archive, page web, lien, capture';

  @override
  String get settingsKeywordsSecurity =>
      'verrouillage, verrou, code, mot de passe, empreinte, biométrie, confidentialité';

  @override
  String get settingsKeywordsCapture =>
      'raccourci global, capture, barre système';

  @override
  String get settingsKeywordsAbout =>
      'aide, syntaxe des requêtes, requête, raccourcis clavier, licence, confidentialité, code source, à propos, version, mise à jour, build';

  @override
  String get tabNotes => 'Notes';

  @override
  String get tabToday => 'Aujourd\'hui';

  @override
  String get settingsWaiting => 'Un réglage t\'attend';

  @override
  String whatsNewTitle(String version) {
    return 'Nouveautés de Cephal $version';
  }

  @override
  String get whatsNewClose => 'Compris';

  @override
  String get whatsNewMenu => 'Nouveautés de chaque version';

  @override
  String get whatsNewHistory => 'Toutes les versions';

  @override
  String get whatsNewInstalled => 'installée';

  @override
  String get webCaptureReading => 'Lecture de la page…';

  @override
  String webCaptureFailed(String reason) {
    return 'La page n\'a pas pu être lue : $reason';
  }

  @override
  String webCaptureKeptAsLink(String reason) {
    return 'La page n\'a pas pu être lue ($reason) : gardée comme lien';
  }

  @override
  String get webCaptureNoAnswer => 'le site n\'a pas répondu';

  @override
  String webCaptureRefused(String code) {
    return 'le site a refusé (erreur $code)';
  }

  @override
  String get webCaptureNotPage => 'ce n\'est pas une page web';

  @override
  String get webCaptureTooBig => 'elle est trop lourde';

  @override
  String get webCaptureSetting => 'Garder le texte des pages partagées';

  @override
  String get webCaptureSettingHint =>
      'Un lien partagé depuis une autre app devient une note avec le texte de la page, lisible hors ligne. Désactivé, il reste un lien.';

  @override
  String get derivedTranscript => 'Transcription';

  @override
  String get derivedPageText => 'Texte de la page';

  @override
  String get derivedImageText => 'Texte de l\'image';

  @override
  String get transcribe => 'Transcrire';

  @override
  String get transcribeWaiting => 'En attente de son tour…';

  @override
  String get transcribeNothingHeard =>
      'Rien d\'audible dans cet enregistrement.';

  @override
  String get pageTextAdd => 'Ajouter le texte de la page';

  @override
  String get imageTextAdd => 'Ajouter le texte de l\'image';

  @override
  String get takeOutOfNote => 'Sortir de la note';

  @override
  String get takeOutOfNoteDone => 'Sorti de la note, dans son dossier';

  @override
  String get newerNoteTitle => 'Créée avec une version plus récente de Cephal';

  @override
  String get newerNoteBody =>
      'Cette note contient un élément que cette version de Cephal ne sait pas afficher. Mets Cephal à jour sur cet appareil pour la modifier. En attendant, tu peux la lire, et rien n\'y est perdu.';

  @override
  String get newerBlock =>
      'Créé avec une version plus récente de Cephal : mets l\'app à jour pour le voir';

  @override
  String get newerItem => 'Élément d\'une version plus récente de Cephal';

  @override
  String get newerItemOpen =>
      'Mets Cephal à jour sur cet appareil pour l\'ouvrir';

  @override
  String get syncNewerVersion =>
      'Un autre appareil a une version plus récente de Cephal. La synchro continue ; mets cet appareil à jour pour tout voir et tout modifier.';

  @override
  String get propertyKeyReserved =>
      'Les noms qui commencent par _ sont réservés à l\'app';

  @override
  String get vaultTitle => 'Coffre';

  @override
  String get vaultIntroTitle => 'Un coffre pour tes mots de passe';

  @override
  String get vaultIntroBody =>
      'Tes mots de passe et tes secrets, chiffrés, sur tes appareils seulement.';

  @override
  String get vaultIntroOpen =>
      'Il s\'ouvre avec Face ID, ton empreinte ou le code de ton téléphone.';

  @override
  String get vaultIntroOpenCode => 'Il s\'ouvre avec un code que tu choisis.';

  @override
  String get vaultIntroSync =>
      'Tes appareils appairés peuvent l\'avoir aussi, une fois que tu les autorises.';

  @override
  String get vaultIntroSheet =>
      'Une feuille de secours à imprimer l\'ouvre si tu perds tout.';

  @override
  String get vaultBeta =>
      'Nouveau dans cette version : garde pour l\'instant une copie de tes mots de passe importants ailleurs.';

  @override
  String get vaultCreate => 'Créer le coffre';

  @override
  String vaultOutdated(String devices) {
    return 'Mets d\'abord Cephal à jour sur : $devices. Puis synchronise-les avec cet appareil.';
  }

  @override
  String get vaultNoKeyring =>
      'Cet ordinateur n\'a pas de trousseau ouvert, l\'endroit où le système garde les secrets. Cephal ne met la clé du coffre nulle part ailleurs. Ouvre ou installe un trousseau (GNOME Keyring, KWallet), puis réessaie.';

  @override
  String get vaultReason => 'Ouvrir le coffre de Cephal';

  @override
  String get vaultCodeTitle => 'Choisis un code';

  @override
  String get vaultCodeHint =>
      'Au moins 6 caractères : des chiffres, ou un mot. Il n\'ouvre le coffre que sur cet appareil.';

  @override
  String get vaultCode => 'Code';

  @override
  String get vaultCodeAgain => 'Le même code encore une fois';

  @override
  String get vaultCodeShort => 'Au moins 6 caractères';

  @override
  String get vaultCodeDiffers => 'Les deux codes ne sont pas les mêmes';

  @override
  String get vaultContinue => 'Continuer';

  @override
  String get vaultSheetTitle => 'Ta feuille de secours';

  @override
  String get vaultSheetBody =>
      'Si tu perds tous tes appareils, cette clé ouvre le coffre depuis une sauvegarde. Personne ne peut t\'en donner une autre. Imprime-la ou recopie-la à la main, puis range-la.';

  @override
  String get vaultSheetSave => 'Enregistrer la feuille pour l\'imprimer (PDF)';

  @override
  String get vaultSheetSaved =>
      'Feuille enregistrée. Une fois imprimée, supprime le fichier.';

  @override
  String get vaultSheetSaveFailed => 'La feuille n\'a pas pu être enregistrée';

  @override
  String get vaultSheetFile => 'Feuille de secours Cephal.pdf';

  @override
  String get vaultSheetDone => 'Je l\'ai';

  @override
  String get vaultSheetLater => 'Plus tard';

  @override
  String get vaultSheetCheckTitle => 'Vérifie ta feuille';

  @override
  String vaultSheetCheck(int number) {
    return 'Tape le groupe $number de la clé.';
  }

  @override
  String get vaultSheetCheckWrong => 'Ce n\'est pas ce que dit la feuille';

  @override
  String get vaultSheetCheckBack => 'Revoir la clé';

  @override
  String get vaultSheetReady => 'Ton coffre est prêt';

  @override
  String get vaultSheetMissing =>
      'Tu n\'as pas encore rangé de feuille de secours. Sans elle, perdre tes appareils, c\'est perdre tes mots de passe.';

  @override
  String get vaultSheetMake => 'Faire la feuille';

  @override
  String get vaultSheetNew => 'Nouvelle feuille de secours';

  @override
  String get vaultSheetNewHint => 'L\'ancienne n\'ouvrira plus le coffre';

  @override
  String get vaultSheetNewConfirm =>
      'Faire une nouvelle feuille ? L\'ancienne n\'ouvrira plus le coffre. Une sauvegarde faite jusqu\'ici s\'ouvre encore avec elle.';

  @override
  String get vaultPdfTitle => 'Feuille de secours - coffre Cephal';

  @override
  String get vaultPdfBody =>
      'Cette clé ouvre le coffre de Cephal si tous les appareils qui l\'ont sont perdus. Garde-la en lieu sûr, loin de tes appareils.';

  @override
  String get vaultPdfHow =>
      'Pour t\'en servir : installe Cephal, restaure une sauvegarde ou appaire un appareil, ouvre le coffre, choisis « J\'ai la feuille de secours », puis tape la clé ou photographie cette feuille. Les majuscules, les espaces et les tirets ne comptent pas.';

  @override
  String get vaultPdfAlone =>
      'La clé seule ne suffit pas : il faut aussi un appareil ou une sauvegarde. Mais qui a les deux peut tout lire.';

  @override
  String vaultPdfDate(String date) {
    return 'Faite le $date.';
  }

  @override
  String get vaultAwayTitle => 'Ton coffre est sur un autre appareil';

  @override
  String get vaultAwayBody =>
      'Demande l\'accès : tu l\'autorises sur un appareil où le coffre est ouvert.';

  @override
  String get vaultAsk => 'Demander l\'accès';

  @override
  String get vaultAskedTitle => 'En attente de ton autre appareil';

  @override
  String get vaultAskedBody =>
      'Ouvre le coffre dessus, les deux appareils sur le même réseau, et touche « Autoriser ».';

  @override
  String get vaultGivenTitle => 'Accès autorisé';

  @override
  String get vaultGivenBody => 'Ton autre appareil a autorisé celui-ci.';

  @override
  String get vaultAccept => 'Ouvrir sur cet appareil';

  @override
  String get vaultHaveSheet => 'J\'ai la feuille de secours';

  @override
  String get vaultSheetEnter => 'Tape la clé de la feuille';

  @override
  String get vaultLockedTitle => 'Le coffre est verrouillé';

  @override
  String get vaultUnlock => 'Ouvrir';

  @override
  String get vaultLock => 'Verrouiller';

  @override
  String get vaultWrongCode => 'Mauvais code';

  @override
  String vaultWait(String time) {
    return 'Trop de mauvais codes. Réessaie dans $time.';
  }

  @override
  String get vaultWrongSheet => 'Cette clé n\'ouvre pas ce coffre';

  @override
  String get vaultBadSheet => 'Une lettre est fausse ou manquante';

  @override
  String get vaultKeyLost =>
      'Cet appareil n\'a plus la clé du coffre. Demande l\'accès à un autre appareil, ou utilise la feuille de secours.';

  @override
  String get vaultDamaged => 'Le coffre est illisible';

  @override
  String get vaultNewer =>
      'Ce coffre vient d\'une version plus récente de Cephal : mets cet appareil à jour.';

  @override
  String get vaultFailed => 'Ça n\'a pas marché';

  @override
  String vaultRequest(String name) {
    return '$name demande à ouvrir le coffre';
  }

  @override
  String get vaultRequestHint =>
      'N\'autorise que si tu as cet appareil sous la main et que tu viens de le demander.';

  @override
  String get vaultAllow => 'Autoriser';

  @override
  String get vaultRefuse => 'Refuser';

  @override
  String vaultAllowed(String name) {
    return '$name pourra ouvrir le coffre à la prochaine synchronisation';
  }

  @override
  String get vaultOnlyHere => 'Ce coffre n\'est que sur cet appareil.';

  @override
  String vaultUnreadable(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versions d\'éléments sont illisibles',
      one: '1 version d\'un élément est illisible',
    );
    return '$_temp0';
  }

  @override
  String get vaultSearch => 'Rechercher dans le coffre…';

  @override
  String get vaultEmpty => 'Rien dans le coffre pour l\'instant';

  @override
  String get vaultEmptyHint =>
      'Ajoute ton premier mot de passe avec le bouton en bas à droite.';

  @override
  String get vaultNoResult => 'Aucun résultat';

  @override
  String get vaultAdd => 'Ajouter';

  @override
  String get vaultLogin => 'Mot de passe';

  @override
  String get vaultLoginHint =>
      'Un site ou une app : nom, identifiant, mot de passe';

  @override
  String get vaultNote => 'Note sécurisée';

  @override
  String get vaultNoteHint =>
      'Un code, une clé de licence, tout ce qui est secret';

  @override
  String get vaultFieldName => 'Nom';

  @override
  String get vaultFieldNameMissing => 'Donne-lui un nom';

  @override
  String get vaultFieldNameHint => 'Exemple : le fournisseur d\'électricité';

  @override
  String get vaultFieldUser => 'Identifiant ou e-mail';

  @override
  String get vaultFieldPassword => 'Mot de passe';

  @override
  String get vaultFieldSite => 'Site';

  @override
  String get vaultFieldTotp => 'Secret du code à usage unique';

  @override
  String get vaultFieldTotpHint =>
      'Les lettres que le site affiche sous son QR code';

  @override
  String get vaultFieldTotpBad => 'Ce n\'est pas un secret de ce type';

  @override
  String get vaultFieldNote => 'Note';

  @override
  String get vaultFieldSecret => 'Texte secret';

  @override
  String get vaultTotp => 'Code à usage unique';

  @override
  String vaultTotpLeft(int seconds) {
    return 'encore $seconds s';
  }

  @override
  String get vaultCopy => 'Copier';

  @override
  String get vaultCopied => 'Copié';

  @override
  String get vaultCopiedSecret => 'Copié, pour 30 secondes';

  @override
  String get vaultShow => 'Afficher';

  @override
  String get vaultHide => 'Masquer';

  @override
  String get vaultOpenSite => 'Ouvrir';

  @override
  String get vaultCopyPassword => 'Copier le mot de passe';

  @override
  String get vaultEdit => 'Modifier';

  @override
  String get vaultSave => 'Enregistrer';

  @override
  String get vaultDelete => 'Mettre dans la corbeille du coffre';

  @override
  String get vaultDeleted => 'Dans la corbeille du coffre pour 30 jours';

  @override
  String get vaultRestore => 'Restaurer';

  @override
  String get vaultTrash => 'Corbeille du coffre';

  @override
  String get vaultTrashEmpty => 'La corbeille du coffre est vide';

  @override
  String get vaultTrashHint =>
      'Les éléments sont effacés 30 jours après leur suppression.';

  @override
  String get vaultHistory => 'Anciens mots de passe';

  @override
  String vaultSince(String date) {
    return 'depuis le $date';
  }

  @override
  String vaultOther(String device, String date) {
    return 'Un autre mot de passe a été enregistré sur $device le $date';
  }

  @override
  String get vaultOtherUse => 'L\'utiliser';

  @override
  String get vaultOtherKeep => 'Garder l\'actuel';

  @override
  String get vaultGenerate => 'Créer un mot de passe';

  @override
  String vaultGenerateLength(int count) {
    return '$count caractères';
  }

  @override
  String get vaultGenerateSymbols => 'Avec des symboles';

  @override
  String get vaultGenerateAnother => 'Un autre';

  @override
  String get vaultGenerateUse => 'Utiliser celui-ci';

  @override
  String get vaultLeave => 'Quitter sans enregistrer ?';

  @override
  String get vaultLeaveYes => 'Quitter';

  @override
  String get vaultSettings => 'Réglages du coffre';

  @override
  String get vaultChangeCode => 'Changer le code de cet appareil';

  @override
  String get vaultUseDevice => 'Ouvrir avec Face ID ou l\'empreinte';

  @override
  String get vaultWayDevice =>
      'Cet appareil ouvre le coffre avec Face ID, l\'empreinte ou son propre code.';

  @override
  String get vaultWayCode => 'Cet appareil ouvre le coffre avec un code.';

  @override
  String get vaultChanged => 'C\'est fait';

  @override
  String get vaultTwo =>
      'Il y a deux coffres : celui-ci, et un plus ancien créé sur un autre appareil.';

  @override
  String get vaultTwoHint =>
      'Si tu as bien créé les deux, réunis-les pour tout avoir au même endroit.';

  @override
  String get vaultJoin => 'Réunir les coffres';

  @override
  String get vaultJoinAsked =>
      'Pour réunir les deux coffres, ouvre le coffre sur l\'autre appareil et touche « Autoriser ».';

  @override
  String get vaultJoinGiven =>
      'L\'autre appareil est d\'accord : les deux coffres peuvent être réunis.';

  @override
  String get vaultOtherApart =>
      'Un autre coffre a été créé sur un autre appareil. Ouvre-le là-bas : il te proposera de les réunir.';

  @override
  String get vaultJoinedTitle => 'Tes coffres sont réunis';

  @override
  String get vaultJoinedBody =>
      'La feuille de secours faite sur cet appareil n\'ouvre plus tout. Garde celle de l\'autre appareil, ou fais-en une nouvelle.';

  @override
  String get vaultJoinedKeep => 'J\'ai l\'autre feuille';

  @override
  String get vaultSheetPhoto => 'Photographier la feuille';

  @override
  String get vaultSheetPhotoUnread =>
      'La clé n\'a pas pu être lue. Prends la photo de plus près, ou tape-la.';

  @override
  String get vaultSheetPhotoCheck =>
      'Vérifie les lettres lues : l\'une d\'elles est fausse';

  @override
  String get vaultAutoLockHour => 'Après 1 heure';

  @override
  String get vaultAutoLock => 'Verrouiller quand je ne l\'utilise pas';

  @override
  String vaultAutoLockAfter(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'Après $minutes minutes',
      one: 'Après 1 minute',
    );
    return '$_temp0';
  }

  @override
  String vaultSearchFor(String query) {
    return 'Chercher « $query » dans le coffre';
  }

  @override
  String get slashSecret => 'Secret';

  @override
  String get slashSecretHint =>
      'Un mot de passe ou un code, gardé dans le coffre';

  @override
  String get secretPick => 'Choisir dans le coffre';

  @override
  String get secretNew => 'Nouveau secret';

  @override
  String get secretCard => 'Secret du coffre';

  @override
  String get secretGone => 'Ce secret n\'est plus dans le coffre';

  @override
  String get secretOpen => 'Détails';

  @override
  String get secretRemoved =>
      'Retiré de la note. Le secret reste dans le coffre.';

  @override
  String get imageResize => 'Glisse pour redimensionner';

  @override
  String get imageSize => 'Taille de l\'image';

  @override
  String get imageSmall => 'Petite';

  @override
  String get imageMedium => 'Moyenne';

  @override
  String get imageLarge => 'Grande';

  @override
  String get imageFull => 'Pleine largeur';

  @override
  String get vaultFillTitle => 'Remplir avec Cephal';

  @override
  String get vaultFillSaveTitle => 'Enregistrer dans le coffre';

  @override
  String vaultFillSaveFor(String place) {
    return 'Mot de passe tapé pour $place';
  }

  @override
  String vaultFillFor(String place) {
    return 'Pour $place';
  }

  @override
  String vaultFillNothing(String place) {
    return 'Rien dans le coffre pour $place';
  }

  @override
  String get vaultFillOthers => 'Autres mots de passe';

  @override
  String vaultFillLocked(String place) {
    return 'Ouvre-le pour remplir $place.';
  }

  @override
  String vaultFillLockedSave(String place) {
    return 'Ouvre-le pour enregistrer le mot de passe tapé pour $place.';
  }

  @override
  String get vaultFillKnown => 'Déjà dans le coffre';

  @override
  String vaultFillSaved(String name) {
    return '$name est dans le coffre';
  }

  @override
  String vaultFillUpdated(String name) {
    return '$name est à jour dans le coffre';
  }

  @override
  String vaultFillChange(String name) {
    return 'Mettre à jour « $name »';
  }

  @override
  String get vaultFillNew => 'Garder comme un nouveau';

  @override
  String get vaultFillChangeHint =>
      'Celui d\'avant reste dans ses « Anciens mots de passe ».';

  @override
  String get vaultFillUpdateButton => 'Mettre à jour';

  @override
  String get vaultFillOpenApp => 'Ouvrir Cephal';

  @override
  String get vaultFillNone =>
      'Il n\'y a pas encore de coffre sur cet appareil. Crée-le dans Cephal.';

  @override
  String get vaultFillAway =>
      'Cet appareil ne peut pas encore ouvrir le coffre. Demande l\'accès dans Cephal.';

  @override
  String get vaultFillUpdate =>
      'Ouvre Cephal une fois pour finir sa mise à jour, puis réessaie.';

  @override
  String vaultFillOtherTitle(String name, String place) {
    return 'Remplir « $name » sur $place ?';
  }

  @override
  String get vaultFillOtherNone =>
      'Ce mot de passe n\'est encore lié à aucun site ni aucune app.';

  @override
  String vaultFillOtherSite(String places, String place) {
    return 'Ce mot de passe est pour $places, et la page est $place. Un faux site peut ressembler au vrai : si cela te surprend, ne remplis pas.';
  }

  @override
  String vaultFillOtherApp(String places, String place) {
    return 'Ce mot de passe est pour $places, et c\'est $place qui le demande. Si cela te surprend, ne remplis pas.';
  }

  @override
  String get vaultFillOnce => 'Remplir cette fois';

  @override
  String get vaultFillAlways => 'Remplir et retenir';

  @override
  String vaultFillDoubtBrowser(String app, String place) {
    return '$app dit que cette page est $place, ce que Cephal ne peut pas vérifier.';
  }

  @override
  String vaultFillDoubtFrame(String page, String place) {
    return 'La page est $page, mais c\'est $place qui demande le mot de passe.';
  }

  @override
  String get vaultFillDoubtApp =>
      'Cephal ne peut pas vérifier de quelle app il s\'agit.';

  @override
  String get vaultFieldApp => 'App';

  @override
  String get vaultFillSetting => 'Remplir et enregistrer les mots de passe';

  @override
  String get vaultFillSettingOn => 'Activé, dans les apps et les sites';

  @override
  String get vaultFillSettingOff =>
      'Dans les apps et les sites, sur ce téléphone';

  @override
  String get vaultFillIntroTitle => 'Les mots de passe sans copier';

  @override
  String get vaultFillIntro =>
      'Quand tu te connectes, Cephal propose d\'enregistrer le mot de passe tapé, puis le remplit la fois suivante. Il reste sur tes appareils.';

  @override
  String get vaultFillStepPhone => 'Choisir Cephal sur ce téléphone';

  @override
  String get vaultFillStepPhoneHint =>
      'Cephal remplace alors le service utilisé, comme celui de Google ou Samsung Pass.';

  @override
  String get vaultFillStepChrome => 'L\'autoriser dans Chrome';

  @override
  String get vaultFillStepChromeHint =>
      'Dans la page qui s\'ouvre, choisis l\'option qui remplit avec un autre service. Chrome ne propose alors plus d\'enregistrer lui-même.';

  @override
  String get vaultFillStepDo => 'Régler';

  @override
  String get vaultFillStepDone => 'Fait';

  @override
  String get vaultFillReady =>
      'C\'est prêt. Connecte-toi quelque part pour essayer.';

  @override
  String get vaultFillTurnOff => 'Ne plus utiliser Cephal';

  @override
  String get vaultAppForget => 'Ne plus lier';

  @override
  String get vaultFillOfferNo => 'Pas maintenant';

  @override
  String get vaultFillPageTitle => 'Saisie automatique';

  @override
  String get selectionStyle => 'Style';

  @override
  String get styleBold => 'Gras';

  @override
  String get styleItalic => 'Italique';

  @override
  String get styleStrike => 'Barré';

  @override
  String get styleHighlight => 'Surligné';

  @override
  String get styleCode => 'Code';
}

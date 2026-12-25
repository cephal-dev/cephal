import share_handler_ios_models

// The share sheet's "Cephal" (FR-9.2). The plugin's controller writes what
// was shared into the app group's defaults and opens the app through its
// `ShareMedia-fr.cephal.cephal` scheme; `lib/services/share_handler_service.dart`
// then saves it in the Inbox. The extension shows no screen of its own.
class ShareViewController: ShareHandlerIosViewController {}

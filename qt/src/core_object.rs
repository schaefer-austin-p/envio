//! `EnvioCore`: the one QObject QML talks to. It owns the `Core` handle and
//! the `Ui` state; events come in through `QtSink` on the Qt thread, `Ui`
//! turns them into model changes and signals, and this file only mirrors
//! those onto the models and Qt signals. The invokables are in `calls.rs`.

// Signal and invokable signatures are the QML API: flat arguments, so the
// repo argument-count gate does not fit this module (the only one it is
// off for).
#![allow(clippy::too_many_arguments)]

#[cxx_qt::bridge]
pub mod qobject {
    unsafe extern "C++" {
        include!("cxx-qt-lib/qstring.h");
        type QString = cxx_qt_lib::QString;

        include!("cxx-qt-lib/qstringlist.h");
        type QStringList = cxx_qt_lib::QStringList;

        include!("cxx-qt-lib/qlist.h");
        type QList_QVariant = cxx_qt_lib::QList<cxx_qt_lib::QVariant>;

        include!("cxx-qt-lib/qmap.h");
        type QMap_QString_QVariant = cxx_qt_lib::QMap<cxx_qt_lib::QMapPair_QString_QVariant>;
    }

    unsafe extern "C++" {
        include!("envio_qt/src/models.cxxqt.h");
        type RowsModel = crate::models::qobject::RowsModel;
    }

    extern "RustQt" {
        #[qobject]
        #[qml_element]
        #[qproperty(bool, ready)]
        #[qproperty(QString, theme)]
        #[qproperty(QString, dark_mode, cxx_name = "darkMode")]
        #[qproperty(bool, images_always, cxx_name = "imagesAlways")]
        #[qproperty(QString, default_account, cxx_name = "defaultAccount")]
        #[qproperty(QStringList, allowed_senders, cxx_name = "allowedSenders")]
        #[qproperty(i32, older_row, cxx_name = "olderRow")]
        #[qproperty(i32, sync_days, cxx_name = "syncDays")]
        #[qproperty(bool, notify_show_text, cxx_name = "notifyShowText")]
        #[qproperty(bool, fullscreen)]
        #[qproperty(i32, list_pane_gu, cxx_name = "listPaneGu")]
        #[qproperty(i32, interface_size, cxx_name = "interfaceSize")]
        // Read-only: `setOpenMessage` below is the (invokable) way to set it.
        #[qproperty(i64, open_message, cxx_name = "openMessage", READ, NOTIFY)]
        // Read-only: `stepFocus` below moves it (keyboard focus row, 0 for none).
        #[qproperty(i64, focus_message, cxx_name = "focusMessage", READ, NOTIFY)]
        // Read-only: they follow `Ui` after every change (`sync_list_flags`).
        #[qproperty(bool, list_is_drafts, cxx_name = "listIsDrafts", READ, NOTIFY)]
        #[qproperty(
            bool,
            selection_has_local,
            cxx_name = "selectionHasLocal",
            READ,
            NOTIFY
        )]
        // Read-only: whether a refresh of the shown list can do anything
        // (`Ui::can_refresh_shown`).
        #[qproperty(bool, can_refresh, cxx_name = "canRefresh", READ, NOTIFY)]
        // Read-only: the account key the shown list refreshes, "" for all
        // (`Ui::refresh_scope_shown`); `refresh` takes it as is.
        #[qproperty(QString, refresh_scope, cxx_name = "refreshScope", READ, NOTIFY)]
        type EnvioCore = super::EnvioCoreRust;
    }

    impl cxx_qt::Threading for EnvioCore {}
    // The saved settings are in the properties at construction (#463).
    impl cxx_qt::Initialize for EnvioCore {}

    // One signal per envio_ui::Signal variant, with flat arguments.
    extern "RustQt" {
        #[qsignal]
        fn notice(self: Pin<&mut EnvioCore>, text: &QString);
        /// Every settings echo from the core, changed or not (a failed save
        /// echoes the old values): what edits in flight are dropped on.
        #[qsignal]
        #[cxx_name = "settingsEchoed"]
        fn settings_echoed(self: Pin<&mut EnvioCore>);
        #[qsignal]
        #[cxx_name = "storeProblem"]
        fn store_problem(self: Pin<&mut EnvioCore>, text: &QString);
        #[qsignal]
        #[cxx_name = "workerRestarted"]
        fn worker_restarted(self: Pin<&mut EnvioCore>, text: &QString);
        #[qsignal]
        fn detected(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            text: &QString,
            needs_confirm: bool,
            setup_json: &QString,
            servers: &QString,
            oauth_provider: &QString,
            app_hint: &QString,
            app_help_url: &QString,
        );
        #[qsignal]
        #[cxx_name = "setupProblem"]
        fn setup_problem(self: Pin<&mut EnvioCore>, email: &QString, text: &QString);
        /// A Microsoft address (#381): a card with a title, not an error line.
        #[qsignal]
        #[cxx_name = "setupRefused"]
        fn setup_refused(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            title: &QString,
            text: &QString,
            manual_ok: bool,
        );
        /// The domain's mail is on Microsoft 365 (#384): a card with sign-in.
        #[qsignal]
        #[cxx_name = "mailOnMicrosoft"]
        fn mail_on_microsoft(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            title: &QString,
            text: &QString,
        );
        /// The browser must open `url`; the answer comes back as a link.
        #[qsignal]
        #[cxx_name = "oauthBrowser"]
        fn oauth_browser(self: Pin<&mut EnvioCore>, email: &QString, url: &QString);
        #[qsignal]
        #[cxx_name = "oauthConfirm"]
        fn oauth_confirm(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            signed_in_as: &QString,
            text: &QString,
        );
        /// The sign-in was for the other kind of account than the pick: the
        /// page asks for the one second sign-in (`confirmOAuth`).
        #[qsignal]
        #[cxx_name = "oauthMismatch"]
        fn oauth_mismatch(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            title: &QString,
            text: &QString,
        );
        /// `outcome` is added, resumed, cancelled, admin, mismatch or failed;
        /// `text` says why when it is none of the first three.
        #[qsignal]
        #[cxx_name = "oauthDone"]
        fn oauth_done(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            outcome: &QString,
            text: &QString,
        );
        #[qsignal]
        #[cxx_name = "trustPrompt"]
        fn trust_prompt(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            service: &QString,
            host: &QString,
            title: &QString,
            fingerprint: &QString,
            hex: &QString,
            text: &QString,
        );
        #[qsignal]
        #[cxx_name = "accountAdded"]
        fn account_added(self: Pin<&mut EnvioCore>, account: &QString, email: &QString);
        #[qsignal]
        #[cxx_name = "confirmRemove"]
        fn confirm_remove(self: Pin<&mut EnvioCore>, account: &QString, text: &QString);
        #[qsignal]
        #[cxx_name = "messageOpened"]
        fn message_opened(self: Pin<&mut EnvioCore>, view: &QMap_QString_QVariant);
        #[qsignal]
        #[cxx_name = "messageUnavailable"]
        fn message_unavailable(self: Pin<&mut EnvioCore>, id: f64, text: &QString);
        #[qsignal]
        #[cxx_name = "attachmentSaved"]
        fn attachment_saved(self: Pin<&mut EnvioCore>, path: &QString);
        #[qsignal]
        #[cxx_name = "listSwitched"]
        fn list_switched(self: Pin<&mut EnvioCore>, folder: f64);
        #[qsignal]
        #[cxx_name = "attachmentFailed"]
        fn attachment_failed(self: Pin<&mut EnvioCore>, id: f64);
        #[qsignal]
        #[cxx_name = "inviteExported"]
        fn invite_exported(self: Pin<&mut EnvioCore>, id: f64, path: &QString);
        #[qsignal]
        #[cxx_name = "inviteExportFailed"]
        fn invite_export_failed(self: Pin<&mut EnvioCore>, id: f64);
        #[qsignal]
        #[cxx_name = "undoOffer"]
        fn undo_offer(self: Pin<&mut EnvioCore>, undo: f64, text: &QString, scope: &QString);
        #[qsignal]
        #[cxx_name = "undoClosed"]
        fn undo_closed(self: Pin<&mut EnvioCore>, undo: f64);
        #[qsignal]
        #[cxx_name = "composeReady"]
        fn compose_ready(
            self: Pin<&mut EnvioCore>,
            compose: f64,
            draft: &QMap_QString_QVariant,
            quoted: &QString,
            note: &QString,
        );
        #[qsignal]
        #[cxx_name = "draftSaved"]
        fn draft_saved(self: Pin<&mut EnvioCore>, compose: f64);
        #[qsignal]
        #[cxx_name = "draftStored"]
        fn draft_stored(self: Pin<&mut EnvioCore>, compose: f64, at_ms: f64);
        #[qsignal]
        #[cxx_name = "composeRefused"]
        fn compose_refused(self: Pin<&mut EnvioCore>, compose: f64, text: &QString);
        #[qsignal]
        fn queued(self: Pin<&mut EnvioCore>, compose: f64, text: &QString);
        #[qsignal]
        fn attached(
            self: Pin<&mut EnvioCore>,
            compose: f64,
            path: &QString,
            name: &QString,
            size: f64,
        );
        #[qsignal]
        #[cxx_name = "attachFailed"]
        fn attach_failed(self: Pin<&mut EnvioCore>, compose: f64, text: &QString);
        #[qsignal]
        #[cxx_name = "searchFailed"]
        fn search_failed(self: Pin<&mut EnvioCore>, text: &QString);
        #[qsignal]
        #[cxx_name = "searchDone"]
        fn search_done(self: Pin<&mut EnvioCore>);
        /// A refresh the app asked for is over (`Signal::Refreshed`); the
        /// ticket is what `refresh` returned.
        #[qsignal]
        fn refreshed(self: Pin<&mut EnvioCore>, ticket: i64);
        #[qsignal]
        #[cxx_name = "statusText"]
        fn status_text(self: Pin<&mut EnvioCore>, account: &QString, text: &QString);
        /// Show this account's Inbox (a notification was clicked); the shell
        /// decides how. Raised through `crate::open_route`.
        #[qsignal]
        #[cxx_name = "openInboxRequested"]
        fn open_inbox_requested(self: Pin<&mut EnvioCore>, account: &QString);
        /// `Core::start` failed; `text` is translated.
        #[qsignal]
        #[cxx_name = "startFailed"]
        fn start_failed(self: Pin<&mut EnvioCore>, text: &QString);
    }

    // Invokables (bodies in calls.rs).
    extern "RustQt" {
        #[qinvokable]
        fn start(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        fn stop(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        #[cxx_name = "setActive"]
        fn set_active(self: Pin<&mut EnvioCore>, active: bool);
        #[qinvokable]
        fn refresh(self: Pin<&mut EnvioCore>, account: &QString) -> i64;
        #[qinvokable]
        #[cxx_name = "ispdbNote"]
        fn ispdb_note(self: &EnvioCore) -> QString;
        #[qinvokable]
        fn detect(self: Pin<&mut EnvioCore>, email: &QString);
        #[qinvokable]
        #[cxx_name = "startOAuth"]
        fn start_oauth(
            self: Pin<&mut EnvioCore>,
            email: &QString,
            account: &QString,
            kind: &QString,
        );
        /// The provider's app-password page for a provider step id; empty
        /// for any other id.
        #[qinvokable]
        #[cxx_name = "appPasswordHelpUrl"]
        fn app_password_help_url(self: &EnvioCore, provider: &QString) -> QString;
        #[qinvokable]
        #[cxx_name = "appPasswordSetup"]
        fn app_password_setup(self: &EnvioCore, provider: &QString, email: &QString) -> QString;
        #[qinvokable]
        #[cxx_name = "oauthRedirect"]
        fn oauth_redirect(self: Pin<&mut EnvioCore>, url: &QString);
        #[qinvokable]
        #[cxx_name = "openLink"]
        fn open_link(self: &EnvioCore, link: &QString);
        #[qinvokable]
        #[cxx_name = "confirmOAuth"]
        fn confirm_oauth(self: Pin<&mut EnvioCore>, accept: bool);
        #[qinvokable]
        #[cxx_name = "cancelOAuth"]
        fn cancel_oauth(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        fn connect(
            self: Pin<&mut EnvioCore>,
            setup_json: &QString,
            password: &QString,
            servers_confirmed: bool,
        );
        #[qinvokable]
        #[cxx_name = "acceptSetupCertificate"]
        fn accept_setup_certificate(self: Pin<&mut EnvioCore>, service: &QString, hex: &QString);
        #[qinvokable]
        #[cxx_name = "acceptCertificate"]
        fn accept_certificate(
            self: Pin<&mut EnvioCore>,
            account: &QString,
            service: &QString,
            hex: &QString,
        );
        #[qinvokable]
        #[cxx_name = "updatePassword"]
        fn update_password(self: Pin<&mut EnvioCore>, account: &QString, password: &QString);
        #[qinvokable]
        #[cxx_name = "switchAnyway"]
        fn switch_anyway(self: Pin<&mut EnvioCore>, account: &QString);
        #[qinvokable]
        #[cxx_name = "removeAccount"]
        fn remove_account(self: Pin<&mut EnvioCore>, account: &QString, confirmed: bool);
        #[qinvokable]
        #[cxx_name = "setAccountLabel"]
        fn set_account_label(self: Pin<&mut EnvioCore>, account: &QString, label: &QString);
        #[qinvokable]
        #[cxx_name = "listFolders"]
        fn list_folders(self: Pin<&mut EnvioCore>, account: &QString);
        #[qinvokable]
        #[cxx_name = "drawerAccount"]
        fn drawer_account(self: Pin<&mut EnvioCore>, account: &QString);
        #[qinvokable]
        #[cxx_name = "openList"]
        fn open_list(self: Pin<&mut EnvioCore>, kind: &QString, id: i64);
        #[qinvokable]
        fn more(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        #[cxx_name = "loadOlder"]
        fn load_older(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        #[cxx_name = "loadOlderNearEnd"]
        fn load_older_near_end(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        #[cxx_name = "setSyncWindow"]
        fn set_sync_window(self: Pin<&mut EnvioCore>, days: i32);
        #[qinvokable]
        #[cxx_name = "setNotify"]
        fn set_notify(self: Pin<&mut EnvioCore>, account: &QString, on: bool);
        #[qinvokable]
        #[cxx_name = "setNotifyText"]
        fn set_notify_text(self: Pin<&mut EnvioCore>, on: bool);
        #[qinvokable]
        #[cxx_name = "chooseFullscreen"]
        fn choose_fullscreen(self: Pin<&mut EnvioCore>, on: bool);
        #[qinvokable]
        #[cxx_name = "chooseInterfaceSize"]
        fn choose_interface_size(self: Pin<&mut EnvioCore>, percent: i32);
        #[qinvokable]
        #[cxx_name = "setListPane"]
        fn set_list_pane(self: Pin<&mut EnvioCore>, gu: i32);
        /// The splitter's bounds and default in gu (the store's constants).
        #[qinvokable]
        #[cxx_name = "listPaneMinGu"]
        fn list_pane_min_gu(self: &EnvioCore) -> i32;
        #[qinvokable]
        #[cxx_name = "listPaneMaxGu"]
        fn list_pane_max_gu(self: &EnvioCore) -> i32;
        #[qinvokable]
        #[cxx_name = "listPaneDefaultGu"]
        fn list_pane_default_gu(self: &EnvioCore) -> i32;
        #[qinvokable]
        fn select(self: Pin<&mut EnvioCore>, id: i64, on: bool);
        #[qinvokable]
        #[cxx_name = "setOpenMessage"]
        fn set_open_message(self: Pin<&mut EnvioCore>, id: i64);
        #[qinvokable]
        #[cxx_name = "stepFocus"]
        fn step_focus(self: Pin<&mut EnvioCore>, delta: i32);
        #[qinvokable]
        #[cxx_name = "openFocused"]
        fn open_focused(self: &EnvioCore) -> i64;
        #[qinvokable]
        #[cxx_name = "messageIndex"]
        fn message_index(self: &EnvioCore, id: i64) -> i64;
        #[qinvokable]
        #[cxx_name = "draftIdOf"]
        fn draft_id_of(self: &EnvioCore, id: i64) -> QString;
        #[qinvokable]
        #[cxx_name = "clearSelection"]
        fn clear_selection(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        fn act(self: Pin<&mut EnvioCore>, action: &QString, folder: i64) -> bool;
        #[qinvokable]
        #[cxx_name = "actOn"]
        fn act_on(
            self: Pin<&mut EnvioCore>,
            ids: &QList_QVariant,
            action: &QString,
            folder: i64,
        ) -> bool;
        #[qinvokable]
        fn undo(self: Pin<&mut EnvioCore>, id: i64);
        #[qinvokable]
        #[cxx_name = "answerInvite"]
        fn answer_invite(self: Pin<&mut EnvioCore>, id: i64, answer: &QString, note: &QString);
        #[qinvokable]
        fn open(self: Pin<&mut EnvioCore>, id: i64, load_images: bool, width_px: i32);
        #[qinvokable]
        fn refit(self: Pin<&mut EnvioCore>, id: i64, width_px: i32);
        #[qinvokable]
        #[cxx_name = "reportImageSizes"]
        fn report_image_sizes(self: Pin<&mut EnvioCore>, id: i64, sizes_json: &QString);
        #[qinvokable]
        #[cxx_name = "allowImagesFrom"]
        fn allow_images_from(self: Pin<&mut EnvioCore>, address: &QString);
        #[qinvokable]
        #[cxx_name = "disallowImagesFrom"]
        fn disallow_images_from(self: Pin<&mut EnvioCore>, address: &QString);
        #[qinvokable]
        #[cxx_name = "saveAttachment"]
        fn save_attachment(self: Pin<&mut EnvioCore>, id: i64, index: i32, dir: &QString);
        #[qinvokable]
        #[cxx_name = "exportInvite"]
        fn export_invite(self: Pin<&mut EnvioCore>, id: i64, dir: &QString);
        #[qinvokable]
        #[cxx_name = "startCompose"]
        fn start_compose(
            self: Pin<&mut EnvioCore>,
            kind: &QString,
            id: i64,
            account: &QString,
            mailto: &QString,
        ) -> f64;
        #[qinvokable]
        #[cxx_name = "draftChanged"]
        fn draft_changed(self: Pin<&mut EnvioCore>, compose: i64, draft_json: &QString);
        #[qinvokable]
        #[cxx_name = "closeCompose"]
        fn close_compose(self: Pin<&mut EnvioCore>, compose: i64, discard: bool);
        #[qinvokable]
        fn send(self: Pin<&mut EnvioCore>, compose: i64, draft_json: &QString);
        #[qinvokable]
        fn attach(self: Pin<&mut EnvioCore>, compose: i64, path: &QString);
        #[qinvokable]
        #[cxx_name = "listOutbox"]
        fn list_outbox(self: Pin<&mut EnvioCore>);
        #[qinvokable]
        #[cxx_name = "decideOutbox"]
        fn decide_outbox(self: Pin<&mut EnvioCore>, item: &QString, decision: &QString);
        #[qinvokable]
        #[cxx_name = "editOutbox"]
        fn edit_outbox(self: Pin<&mut EnvioCore>, item: &QString) -> f64;
        #[qinvokable]
        fn search(self: Pin<&mut EnvioCore>, scope: &QString, query: &QString, server: bool);
        #[qinvokable]
        fn autocomplete(self: Pin<&mut EnvioCore>, query: &QString);
        #[qinvokable]
        #[cxx_name = "addContact"]
        fn add_contact(self: Pin<&mut EnvioCore>, name: &QString, address: &QString);
        #[qinvokable]
        #[cxx_name = "saveSettings"]
        fn save_settings(
            self: Pin<&mut EnvioCore>,
            theme: &QString,
            dark_mode: &QString,
            images_always: bool,
            default_account: &QString,
        );
        #[qinvokable]
        #[cxx_name = "countText"]
        fn count_text(self: &EnvioCore, kind: &QString, n: i32) -> QString;
        #[qinvokable]
        #[cxx_name = "linkView"]
        fn link_view(self: &EnvioCore, url: &QString) -> QMap_QString_QVariant;
        #[qinvokable]
        #[cxx_name = "dateBucket"]
        fn date_bucket(self: &EnvioCore, unix_secs: i64) -> QString;
    }

    // The models are created in QML (`RowsModel { kind: "messages" }`;
    // cxx-qt cannot construct a QObject from Rust) and handed over with
    // `attachModel`, which brings them up to date.
    unsafe extern "RustQt" {
        #[qinvokable]
        #[cxx_name = "attachModel"]
        unsafe fn attach_model(self: Pin<&mut EnvioCore>, model: *mut RowsModel);
    }
}

use std::collections::HashMap;

use cxx_qt::CxxQtThread;
use cxx_qt_lib::{QString, QStringList};
use envio_core::{Core, Settings};
use envio_ui::{Model, Ui};

use crate::models::qobject::RowsModel;

#[derive(Default)]
pub struct EnvioCoreRust {
    pub(crate) ready: bool,
    pub(crate) theme: QString,
    pub(crate) dark_mode: QString,
    pub(crate) images_always: bool,
    pub(crate) default_account: QString,
    pub(crate) allowed_senders: QStringList,
    /// `envio_ui::OlderRow` as 0 hidden, 1 ready, 2 loading, 3 done.
    pub(crate) older_row: i32,
    /// The sync window in days; 0 is all mail.
    pub(crate) sync_days: i32,
    /// "Show sender and subject" in new-mail notifications.
    pub(crate) notify_show_text: bool,
    /// The Fullscreen switch in Appearance.
    pub(crate) fullscreen: bool,
    /// The two-pane layout's list width in grid units (the splitter).
    pub(crate) list_pane_gu: i32,
    /// The desktop interface size in percent (100, 115, 125, 150).
    pub(crate) interface_size: i32,
    /// The message the reader shows; 0 for none (`Ui::open_message`).
    pub(crate) open_message: i64,
    /// The keyboard-focus row; 0 for none (`Ui::focus_message`).
    pub(crate) focus_message: i64,
    /// The shown list is a Drafts-role folder (`Ui::list_is_drafts`).
    pub(crate) list_is_drafts: bool,
    /// The selection holds a pseudo-row (`Ui::selection_has_local`).
    pub(crate) selection_has_local: bool,
    /// A refresh of the shown list can do something (`Ui::can_refresh_shown`).
    pub(crate) can_refresh: bool,
    /// `Ui::refresh_scope_shown`, "" for every account.
    pub(crate) refresh_scope: QString,
    /// The last ticket `refresh` handed out (0 is nobody's).
    pub(crate) next_refresh: i64,
    pub(crate) core: Option<Core>,
    pub(crate) ui: Ui,
    pub(crate) models: HashMap<Model, Box<CxxQtThread<RowsModel>>>,
    /// The settings as last received: `saveSettings` changes four fields.
    pub(crate) settings: Settings,
    pub(crate) next_compose: i64,
    pub(crate) opened_inboxes: bool,
}

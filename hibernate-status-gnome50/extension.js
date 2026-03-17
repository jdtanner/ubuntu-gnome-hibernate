// Hibernate Status Button — GNOME 50 fork
// Original: https://github.com/arelange/gnome-shell-extension-hibernate-status
// Authors: arelange, p91paul, slaclau
// GNOME 50 port: updated to use the new ShutdownItem/QuickSettingsItem API
//
// GNOME 50 changes from earlier versions:
//   - system.js no longer exports _systemItem with a plain PopupMenu
//   - The power menu is now ShutdownItem (a QuickSettingsItem with hasMenu)
//   - Menu items are added via this.menu.addAction() on ShutdownItem
//   - Access path: Main.panel.statusArea.quickSettings._system._systemItem.menu
//   - systemActions.js has no hibernate action; we call loginManager directly
//   - PopupMenus are now St widgets (no .actor); menu structure is otherwise
//     compatible with addMenuItem/addAction

import Gio from 'gi://Gio';
import GLib from 'gi://GLib';

import * as LoginManager from 'resource:///org/gnome/shell/misc/loginManager.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';

export default class HibernateStatusExtension extends Extension {

    // -----------------------------------------------------------------------
    // loginManager helpers — call logind D-Bus directly
    // -----------------------------------------------------------------------

    _canHibernate(callback) {
        const lm = this._loginManager;
        if (lm._proxy) {
            lm._proxy.call(
                'CanHibernate', null,
                Gio.DBusCallFlags.NONE, -1, null,
                (proxy, result) => {
                    try {
                        const [answer] = proxy.call_finish(result).deep_unpack();
                        callback(!['no', 'na'].includes(answer));
                    } catch {
                        callback(false);
                    }
                }
            );
        } else {
            this._idleSource = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
                callback(false);
                this._idleSource = null;
                return GLib.SOURCE_REMOVE;
            });
        }
    }

    _doHibernate() {
        const lm = this._loginManager;
        if (lm._proxy) {
            lm._proxy.call(
                'Hibernate',
                GLib.Variant.new('(b)', [true]),
                Gio.DBusCallFlags.NONE, -1, null, null
            );
        }
    }

    // -----------------------------------------------------------------------
    // Menu wiring
    // -----------------------------------------------------------------------

    _getShutdownMenu() {
        // GNOME 50 path:
        //   quickSettings._system          → Indicator (SystemIndicator)
        //   ._systemItem                   → SystemItem (QuickSettingsItem)
        //   .menu                          → ShutdownItem.menu (PopupMenu)
        try {
            return Main.panel.statusArea.quickSettings._system._systemItem.menu;
        } catch {
            return null;
        }
    }

    _addHibernateItem(menu) {
        // Add a separator then the Hibernate item before the Log Out separator.
        // The menu structure (from system.js) is:
        //   Suspend, Restart…, Power Off…, [separator], Log Out…, Switch User…
        // We insert Hibernate after Power Off… (index 3) so it sits just
        // before the separator.

        this._separator = new PopupMenu.PopupSeparatorMenuItem();
        this._hibernateItem = menu.addAction(_('Hibernate…'), () => {
            Main.panel.closeQuickSettings();
            this._doHibernate();
        });

        // Move our item to sit after Power Off (position 3)
        // addAction appends, so we re-insert at the right place.
        menu.moveMenuItem(this._hibernateItem, 3);
    }

    _updateVisibility() {
        if (!this._hibernateItem) return;
        this._canHibernate(canDo => {
            if (this._hibernateItem)
                this._hibernateItem.visible = canDo && !Main.sessionMode.isLocked;
        });
    }

    _hookMenu(menu) {
        this._addHibernateItem(menu);

        // Refresh visibility each time the menu opens
        this._menuOpenId = menu.connect('open-state-changed', (m, open) => {
            if (open) this._updateVisibility();
        });

        this._updateVisibility();
    }

    // -----------------------------------------------------------------------
    // Extension lifecycle
    // -----------------------------------------------------------------------

    enable() {
        this._loginManager = LoginManager.getLoginManager();
        this._hibernateItem = null;
        this._separator = null;
        this._menuOpenId = null;
        this._idleSource = null;
        this._queueSource = null;

        const menu = this._getShutdownMenu();
        if (menu) {
            this._hookMenu(menu);
        } else {
            // quickSettings may not be ready yet — wait for idle
            this._queueSource = GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
                const m = this._getShutdownMenu();
                if (!m) return GLib.SOURCE_CONTINUE;
                this._hookMenu(m);
                this._queueSource = null;
                return GLib.SOURCE_REMOVE;
            });
        }
    }

    disable() {
        // Disconnect menu listener
        if (this._menuOpenId) {
            const menu = this._getShutdownMenu();
            if (menu) menu.disconnect(this._menuOpenId);
            this._menuOpenId = null;
        }

        // Remove our menu item
        if (this._hibernateItem) {
            this._hibernateItem.destroy();
            this._hibernateItem = null;
        }

        if (this._separator) {
            this._separator.destroy();
            this._separator = null;
        }

        // Cancel any pending idle sources
        if (this._queueSource) {
            GLib.Source.remove(this._queueSource);
            this._queueSource = null;
        }
        if (this._idleSource) {
            GLib.Source.remove(this._idleSource);
            this._idleSource = null;
        }

        this._loginManager = null;
    }
}

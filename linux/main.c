// Teext: a tiny plain-text editor. Linux version (GTK 3).
// One window per process, like Notepad.
#include <gtk/gtk.h>
#include <string.h>

#define DEFAULT_SIZE 11

typedef struct {
    gboolean insert;
    int offset;
    char *text;
    int group;  // edits sharing a group are undone together
    gboolean typing;  // a typed character that a following one may join
} Edit;

static GtkWidget *window, *view, *search_bar, *search_entry, *replace_box, *replace_entry;
static GtkTextBuffer *buffer;
static GtkCssProvider *css;
static char *path;
static gboolean crlf, wrap = TRUE, replaying, title_dirty;
static int font_size = DEFAULT_SIZE;
static GPtrArray *undo_stack, *redo_stack;
static int group, saved_group, depth;

// ---- settings ----

static char *config_path(void) {
    return g_build_filename(g_get_user_config_dir(), "teext.ini", NULL);
}

static void load_settings(void) {
    GKeyFile *k = g_key_file_new();
    char *p = config_path();
    if (g_key_file_load_from_file(k, p, G_KEY_FILE_NONE, NULL)) {
        int s = g_key_file_get_integer(k, "teext", "font_size", NULL);
        if (s >= 6 && s <= 96) font_size = s;
        if (g_key_file_has_key(k, "teext", "wrap", NULL))
            wrap = g_key_file_get_boolean(k, "teext", "wrap", NULL);
    }
    g_free(p);
    g_key_file_free(k);
}

static void save_settings(void) {
    GKeyFile *k = g_key_file_new();
    char *p = config_path();
    g_key_file_set_integer(k, "teext", "font_size", font_size);
    g_key_file_set_boolean(k, "teext", "wrap", wrap);
    g_mkdir_with_parents(g_get_user_config_dir(), 0700);
    g_key_file_save_to_file(k, p, NULL);
    g_free(p);
    g_key_file_free(k);
}

static void apply_view(void) {
    char *s = g_strdup_printf("textview { font-family: monospace; font-size: %dpt; }", font_size);
    gtk_css_provider_load_from_data(css, s, -1, NULL);
    g_free(s);
    gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(view), wrap ? GTK_WRAP_WORD_CHAR : GTK_WRAP_NONE);
}

static void set_size(int s) {
    font_size = CLAMP(s, 6, 96);
    apply_view();
    save_settings();
}

// ---- undo / redo ----

static void edit_free(gpointer p) {
    Edit *e = p;
    g_free(e->text);
    g_free(e);
}

static int current_group(void) {
    return undo_stack->len ? ((Edit *)g_ptr_array_index(undo_stack, undo_stack->len - 1))->group : 0;
}

static void update_title(void) {
    char *name = path ? g_filename_display_basename(path) : g_strdup("Untitled");
    title_dirty = current_group() != saved_group;
    char *title = g_strdup_printf("%s%s - Teext", title_dirty ? "*" : "", name);
    gtk_window_set_title(GTK_WINDOW(window), title);
    g_free(title);
    g_free(name);
}

static void record(gboolean insert, int offset, char *text) {
    g_ptr_array_set_size(redo_stack, 0);
    // A typed character (not a space) right after the last one joins its undo step,
    // so Ctrl+Z takes back a word at a time. Never join a step that was saved.
    gboolean typing = insert && depth == 1 && g_utf8_strlen(text, -1) == 1 &&
                      !g_unichar_isspace(g_utf8_get_char(text));
    Edit *last = undo_stack->len ? g_ptr_array_index(undo_stack, undo_stack->len - 1) : NULL;
    if (typing && last && last->typing && last->group != saved_group &&
        last->offset + g_utf8_strlen(last->text, -1) == offset) {
        char *joined = g_strconcat(last->text, text, NULL);
        g_free(last->text);
        g_free(text);
        last->text = joined;
        depth = 2;
        return;
    }
    Edit *e = g_new(Edit, 1);
    // Within one user action (paste over selection) edits share a group.
    *e = (Edit){insert, offset, text, depth > 1 ? group : ++group, typing};
    if (depth == 1) depth = 2;
    g_ptr_array_add(undo_stack, e);
}

static void on_insert(GtkTextBuffer *b, GtkTextIter *at, char *text, int len, gpointer u) {
    if (!replaying) record(TRUE, gtk_text_iter_get_offset(at), g_strndup(text, len));
}

static void on_delete(GtkTextBuffer *b, GtkTextIter *start, GtkTextIter *end, gpointer u) {
    if (!replaying)
        record(FALSE, gtk_text_iter_get_offset(start), gtk_text_buffer_get_text(b, start, end, TRUE));
}

static void on_begin(GtkTextBuffer *b, gpointer u) { depth = 1; }
static void on_end(GtkTextBuffer *b, gpointer u) { depth = 0; }

static void replay(GPtrArray *from, GPtrArray *to, gboolean undoing) {
    if (!from->len) return;
    int g = ((Edit *)g_ptr_array_index(from, from->len - 1))->group;
    GtkTextIter a, z;
    replaying = TRUE;
    while (from->len && ((Edit *)g_ptr_array_index(from, from->len - 1))->group == g) {
        Edit *e = g_ptr_array_steal_index(from, from->len - 1);
        gtk_text_buffer_get_iter_at_offset(buffer, &a, e->offset);
        if (e->insert != undoing) {
            gtk_text_buffer_insert(buffer, &a, e->text, -1);
        } else {
            gtk_text_buffer_get_iter_at_offset(buffer, &z, e->offset + g_utf8_strlen(e->text, -1));
            gtk_text_buffer_delete(buffer, &a, &z);
        }
        gtk_text_buffer_place_cursor(buffer, &a);
        g_ptr_array_add(to, e);
    }
    replaying = FALSE;
    gtk_text_view_scroll_mark_onscreen(GTK_TEXT_VIEW(view), gtk_text_buffer_get_insert(buffer));
    update_title();
}

// ---- files ----

static void show_error(const char *message) {
    GtkWidget *d = gtk_message_dialog_new(GTK_WINDOW(window), GTK_DIALOG_MODAL, GTK_MESSAGE_ERROR,
                                          GTK_BUTTONS_CLOSE, "%s", message);
    gtk_dialog_run(GTK_DIALOG(d));
    gtk_widget_destroy(d);
}

static void set_text(const char *text) {
    replaying = TRUE;
    gtk_text_buffer_set_text(buffer, text, -1);
    replaying = FALSE;
    g_ptr_array_set_size(undo_stack, 0);
    g_ptr_array_set_size(redo_stack, 0);
    saved_group = 0;
    GtkTextIter start;
    gtk_text_buffer_get_start_iter(buffer, &start);
    gtk_text_buffer_place_cursor(buffer, &start);
}

static void open_file(const char *p) {
    char *data = NULL;
    gsize len = 0;
    GError *err = NULL;
    if (!g_file_get_contents(p, &data, &len, &err)) {
        if (!g_error_matches(err, G_FILE_ERROR, G_FILE_ERROR_NOENT)) {
            show_error(err->message);
            g_error_free(err);
            return;
        }
        g_error_free(err);  // new file: created on first save
        data = g_strdup("");
    }
    if (!g_utf8_validate(data, len, NULL)) {
        show_error("This file is not UTF-8 text, so it was not opened.");
        g_free(data);
        return;
    }
    // Edit with LF; restore CRLF on save, but only if the file used it consistently.
    gsize newlines = 0, pairs = 0;
    for (gsize i = 0; i < len; i++)
        if (data[i] == '\n') {
            newlines++;
            if (i && data[i - 1] == '\r') pairs++;
        }
    crlf = pairs && pairs == newlines;
    if (crlf) {
        char *out = data;
        for (char *in = data; *in; in++)
            if (!(in[0] == '\r' && in[1] == '\n')) *out++ = *in;
        *out = 0;
    }
    char *copy = g_strdup(p);
    g_free(path);
    path = copy;
    set_text(data);
    g_free(data);
    update_title();
}

static char *choose_file(gboolean saving) {
    GtkFileChooserNative *d = gtk_file_chooser_native_new(
        saving ? "Save As" : "Open", GTK_WINDOW(window),
        saving ? GTK_FILE_CHOOSER_ACTION_SAVE : GTK_FILE_CHOOSER_ACTION_OPEN, NULL, NULL);
    if (saving) gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(d), TRUE);
    char *result = NULL;
    if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(d)) == GTK_RESPONSE_ACCEPT)
        result = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(d));
    g_object_unref(d);
    return result;
}

static gboolean save(gboolean save_as) {
    char *target = (save_as || !path) ? choose_file(TRUE) : g_strdup(path);
    if (!target) return FALSE;

    GtkTextIter a, z;
    gtk_text_buffer_get_bounds(buffer, &a, &z);
    char *text = gtk_text_buffer_get_text(buffer, &a, &z, TRUE);
    if (crlf) {
        // Pasted text may already have CRLF: normalise it to LF first.
        char *out = text;
        for (char *in = text; *in; in++)
            if (!(in[0] == '\r' && in[1] == '\n')) *out++ = *in;
        *out = 0;
        char **lines = g_strsplit(text, "\n", -1);
        g_free(text);
        text = g_strjoinv("\r\n", lines);
        g_strfreev(lines);
    }
    // g_file_replace keeps permissions and symlinks intact.
    GFile *f = g_file_new_for_path(target);
    GError *err = NULL;
    gboolean ok = g_file_replace_contents(f, text, strlen(text), NULL, FALSE,
                                          G_FILE_CREATE_NONE, NULL, NULL, &err);
    g_object_unref(f);
    g_free(text);
    if (ok) {
        g_free(path);
        path = target;
        saved_group = current_group();
        update_title();
    } else {
        show_error(err->message);
        g_error_free(err);
        g_free(target);
    }
    return ok;
}

// Returns TRUE if it's fine to throw away the current text.
static gboolean confirm_discard(void) {
    if (current_group() == saved_group) return TRUE;
    GtkWidget *d = gtk_message_dialog_new(GTK_WINDOW(window), GTK_DIALOG_MODAL, GTK_MESSAGE_QUESTION,
                                          GTK_BUTTONS_NONE, "Save changes?");
    gtk_dialog_add_buttons(GTK_DIALOG(d), "Don't Save", GTK_RESPONSE_NO, "Cancel",
                           GTK_RESPONSE_CANCEL, "Save", GTK_RESPONSE_YES, NULL);
    gtk_dialog_set_default_response(GTK_DIALOG(d), GTK_RESPONSE_YES);
    int r = gtk_dialog_run(GTK_DIALOG(d));
    gtk_widget_destroy(d);
    if (r == GTK_RESPONSE_YES) return save(FALSE);
    return r == GTK_RESPONSE_NO;
}

static gboolean on_close(GtkWidget *w, GdkEvent *e, gpointer u) { return !confirm_discard(); }

// ---- find ----

static const GtkTextSearchFlags search_flags = GTK_TEXT_SEARCH_CASE_INSENSITIVE | GTK_TEXT_SEARCH_TEXT_ONLY;

static void find(gboolean forward) {
    const char *q = gtk_entry_get_text(GTK_ENTRY(search_entry));
    if (!*q) return;
    GtkTextIter a, z, from, s, e;
    gtk_text_buffer_get_selection_bounds(buffer, &a, &z);
    gboolean found = forward ? gtk_text_iter_forward_search(&z, q, search_flags, &s, &e, NULL)
                             : gtk_text_iter_backward_search(&a, q, search_flags, &s, &e, NULL);
    if (!found) {  // wrap around
        if (forward) {
            gtk_text_buffer_get_start_iter(buffer, &from);
            found = gtk_text_iter_forward_search(&from, q, search_flags, &s, &e, NULL);
        } else {
            gtk_text_buffer_get_end_iter(buffer, &from);
            found = gtk_text_iter_backward_search(&from, q, search_flags, &s, &e, NULL);
        }
    }
    if (found) {
        gtk_text_buffer_select_range(buffer, &s, &e);
        gtk_text_view_scroll_to_iter(GTK_TEXT_VIEW(view), &s, 0.1, FALSE, 0, 0);
    }
}

static void on_search_activate(GtkEntry *entry, gpointer u) { find(TRUE); }

// Replaces the selection if it is a match, then moves to the next match.
static void replace_one(void) {
    const char *q = gtk_entry_get_text(GTK_ENTRY(search_entry));
    if (!*q) return;
    GtkTextIter a, z, s, e;
    if (gtk_text_buffer_get_selection_bounds(buffer, &a, &z) &&
        gtk_text_iter_forward_search(&a, q, search_flags, &s, &e, &z) &&
        gtk_text_iter_equal(&s, &a) && gtk_text_iter_equal(&e, &z)) {
        gtk_text_buffer_begin_user_action(buffer);
        gtk_text_buffer_delete(buffer, &a, &z);
        gtk_text_buffer_insert(buffer, &a, gtk_entry_get_text(GTK_ENTRY(replace_entry)), -1);
        gtk_text_buffer_end_user_action(buffer);
        gtk_text_buffer_place_cursor(buffer, &a);
    }
    find(TRUE);
}

// Replaces every match as one undoable step.
static void replace_all(void) {
    const char *q = gtk_entry_get_text(GTK_ENTRY(search_entry));
    if (!*q) return;
    const char *with = gtk_entry_get_text(GTK_ENTRY(replace_entry));
    GtkTextIter at, s, e;
    gtk_text_buffer_get_start_iter(buffer, &at);
    gtk_text_buffer_begin_user_action(buffer);
    while (gtk_text_iter_forward_search(&at, q, search_flags, &s, &e, NULL)) {
        gtk_text_buffer_delete(buffer, &s, &e);
        gtk_text_buffer_insert(buffer, &s, with, -1);  // leaves s after the new text
        at = s;
    }
    gtk_text_buffer_end_user_action(buffer);
    gtk_text_buffer_place_cursor(buffer, &at);
}

static void on_replace_activate(GtkEntry *entry, gpointer u) { replace_one(); }
static void on_replace_clicked(GtkButton *b, gpointer u) { replace_one(); }
static void on_replace_all_clicked(GtkButton *b, gpointer u) { replace_all(); }

static void show_search(gboolean replacing) {
    gtk_widget_set_visible(replace_box, replacing);
    gtk_search_bar_set_search_mode(GTK_SEARCH_BAR(search_bar), TRUE);
    gtk_widget_grab_focus(search_entry);
}

// ---- keyboard ----

static gboolean on_key(GtkWidget *w, GdkEventKey *ev, gpointer u) {
    gboolean shift = ev->state & GDK_SHIFT_MASK;
    guint key = gdk_keyval_to_lower(ev->keyval);
    // With a non-Latin layout (Cyrillic, Greek...) read shortcuts from the first layout.
    guint latin;
    if ((ev->state & GDK_CONTROL_MASK) && gdk_keyval_to_unicode(key) > 0x7f &&
        gdk_keymap_translate_keyboard_state(gdk_keymap_get_for_display(gdk_window_get_display(ev->window)),
                                            ev->hardware_keycode, ev->state, 0, &latin, NULL, NULL, NULL))
        key = gdk_keyval_to_lower(latin);

    if (key == GDK_KEY_Escape && gtk_search_bar_get_search_mode(GTK_SEARCH_BAR(search_bar))) {
        gtk_search_bar_set_search_mode(GTK_SEARCH_BAR(search_bar), FALSE);
        gtk_widget_grab_focus(view);
        return TRUE;
    }
    // Return keeps the current line's indentation.
    if ((key == GDK_KEY_Return || key == GDK_KEY_KP_Enter) && gtk_widget_has_focus(view) &&
        !(ev->state & (GDK_CONTROL_MASK | GDK_SHIFT_MASK | GDK_MOD1_MASK))) {
        // An input method composing text uses Return to confirm it: let it go first.
        if (gtk_text_view_im_context_filter_keypress(GTK_TEXT_VIEW(view), ev)) return TRUE;
        GtkTextIter at, start, end;
        gtk_text_buffer_get_selection_bounds(buffer, &at, &end);  // the newline goes at the start
        start = at;
        gtk_text_iter_set_line_offset(&start, 0);
        end = start;
        while (gtk_text_iter_compare(&end, &at) < 0 &&
               (gtk_text_iter_get_char(&end) == ' ' || gtk_text_iter_get_char(&end) == '\t'))
            gtk_text_iter_forward_char(&end);
        char *indent = gtk_text_buffer_get_text(buffer, &start, &end, FALSE);
        char *text = g_strconcat("\n", indent, NULL);
        gtk_text_buffer_begin_user_action(buffer);
        gtk_text_buffer_delete_selection(buffer, TRUE, TRUE);
        gtk_text_buffer_insert_interactive_at_cursor(buffer, text, -1, TRUE);
        gtk_text_buffer_end_user_action(buffer);
        gtk_text_view_scroll_mark_onscreen(GTK_TEXT_VIEW(view), gtk_text_buffer_get_insert(buffer));
        g_free(text);
        g_free(indent);
        return TRUE;
    }
    // Alt+A: Replace All, while the replace controls are showing.
    if (key == GDK_KEY_a && (ev->state & GDK_MOD1_MASK) && !(ev->state & GDK_CONTROL_MASK) &&
        gtk_search_bar_get_search_mode(GTK_SEARCH_BAR(search_bar)) &&
        gtk_widget_get_visible(replace_box)) {
        replace_all();
        return TRUE;
    }
    if (!(ev->state & GDK_CONTROL_MASK)) return FALSE;
    gboolean in_text = gtk_widget_has_focus(view);

    switch (key) {
    case GDK_KEY_n: {
        char *self = g_file_read_link("/proc/self/exe", NULL);
        char *args[] = {self, NULL};
        if (self) g_spawn_async(NULL, args, NULL, G_SPAWN_DEFAULT, NULL, NULL, NULL, NULL);
        g_free(self);
        return TRUE;
    }
    case GDK_KEY_o: {
        if (!confirm_discard()) return TRUE;
        char *p = choose_file(FALSE);
        if (p) open_file(p);
        g_free(p);
        return TRUE;
    }
    case GDK_KEY_s: save(shift); return TRUE;
    case GDK_KEY_w:
    case GDK_KEY_q: gtk_window_close(GTK_WINDOW(window)); return TRUE;
    case GDK_KEY_z:
        if (!in_text) return FALSE;
        if (shift) replay(redo_stack, undo_stack, FALSE);
        else replay(undo_stack, redo_stack, TRUE);
        return TRUE;
    case GDK_KEY_y:
        if (!in_text) return FALSE;
        replay(redo_stack, undo_stack, FALSE);
        return TRUE;
    case GDK_KEY_f: show_search(FALSE); return TRUE;
    case GDK_KEY_h: show_search(TRUE); return TRUE;
    case GDK_KEY_g: find(!shift); return TRUE;
    case GDK_KEY_plus:
    case GDK_KEY_equal:
    case GDK_KEY_KP_Add: set_size(font_size + 1); return TRUE;
    case GDK_KEY_minus:
    case GDK_KEY_KP_Subtract: set_size(font_size - 1); return TRUE;
    case GDK_KEY_0:
    case GDK_KEY_KP_0: set_size(DEFAULT_SIZE); return TRUE;
    case GDK_KEY_r:
        wrap = !wrap;
        apply_view();
        save_settings();
        return TRUE;
    }
    return FALSE;
}

// Only touch the title when the saved/unsaved state flips, not on every keystroke.
static void on_changed(GtkTextBuffer *b, gpointer u) {
    if (!replaying && (current_group() != saved_group) != title_dirty) update_title();
}

int main(int argc, char **argv) {
    gtk_init(&argc, &argv);
    load_settings();
    undo_stack = g_ptr_array_new_with_free_func(edit_free);
    redo_stack = g_ptr_array_new_with_free_func(edit_free);

    window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
    gtk_window_set_default_size(GTK_WINDOW(window), 700, 500);

    view = gtk_text_view_new();
    buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(view));
    gtk_text_view_set_left_margin(GTK_TEXT_VIEW(view), 6);
    gtk_text_view_set_right_margin(GTK_TEXT_VIEW(view), 6);
    css = gtk_css_provider_new();
    gtk_style_context_add_provider(gtk_widget_get_style_context(view), GTK_STYLE_PROVIDER(css),
                                   GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    apply_view();

    GtkWidget *scroll = gtk_scrolled_window_new(NULL, NULL);
    gtk_container_add(GTK_CONTAINER(scroll), view);

    search_entry = gtk_search_entry_new();
    gtk_entry_set_width_chars(GTK_ENTRY(search_entry), 30);
    replace_entry = gtk_entry_new();
    gtk_entry_set_placeholder_text(GTK_ENTRY(replace_entry), "Replace with");
    gtk_entry_set_width_chars(GTK_ENTRY(replace_entry), 20);
    GtkWidget *replace_button = gtk_button_new_with_mnemonic("_Replace");
    GtkWidget *all_button = gtk_button_new_with_mnemonic("Replace _All");
    replace_box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    gtk_box_pack_start(GTK_BOX(replace_box), replace_entry, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(replace_box), replace_button, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(replace_box), all_button, FALSE, FALSE, 0);
    gtk_widget_show_all(replace_box);  // show_all skips widgets marked no_show_all, so mark it after
    gtk_widget_set_no_show_all(replace_box, TRUE);
    gtk_widget_hide(replace_box);
    GtkWidget *bar_box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6);
    gtk_box_pack_start(GTK_BOX(bar_box), search_entry, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(bar_box), replace_box, FALSE, FALSE, 0);
    search_bar = gtk_search_bar_new();
    gtk_container_add(GTK_CONTAINER(search_bar), bar_box);
    gtk_search_bar_connect_entry(GTK_SEARCH_BAR(search_bar), GTK_ENTRY(search_entry));

    GtkWidget *box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
    gtk_box_pack_start(GTK_BOX(box), search_bar, FALSE, FALSE, 0);
    gtk_box_pack_start(GTK_BOX(box), scroll, TRUE, TRUE, 0);
    gtk_container_add(GTK_CONTAINER(window), box);

    // These run before the default handlers, while the iterators still describe the old text.
    g_signal_connect(buffer, "insert-text", G_CALLBACK(on_insert), NULL);
    g_signal_connect(buffer, "delete-range", G_CALLBACK(on_delete), NULL);
    g_signal_connect(buffer, "begin-user-action", G_CALLBACK(on_begin), NULL);
    g_signal_connect(buffer, "end-user-action", G_CALLBACK(on_end), NULL);
    g_signal_connect(buffer, "changed", G_CALLBACK(on_changed), NULL);
    g_signal_connect(search_entry, "activate", G_CALLBACK(on_search_activate), NULL);
    g_signal_connect(replace_entry, "activate", G_CALLBACK(on_replace_activate), NULL);
    g_signal_connect(replace_button, "clicked", G_CALLBACK(on_replace_clicked), NULL);
    g_signal_connect(all_button, "clicked", G_CALLBACK(on_replace_all_clicked), NULL);
    g_signal_connect(window, "key-press-event", G_CALLBACK(on_key), NULL);
    g_signal_connect(window, "delete-event", G_CALLBACK(on_close), NULL);
    g_signal_connect(window, "destroy", G_CALLBACK(gtk_main_quit), NULL);

    update_title();
    gtk_widget_show_all(window);
    gtk_widget_grab_focus(view);
    if (argc > 1) open_file(argv[1]);
    gtk_main();
    return 0;
}

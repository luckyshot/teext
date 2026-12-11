// Teext: a tiny plain-text editor. macOS version (AppKit).
#import <Cocoa/Cocoa.h>

static NSString *const kFontSize = @"FontSize";
static NSString *const kWrap = @"WordWrap";
static NSString *const kViewChanged = @"TeextViewChanged";
static NSString *const kWindowSize = @"WindowSize";
static const CGFloat kDefaultSize = 13;

static NSFont *editorFont(void) {
    CGFloat size = [NSUserDefaults.standardUserDefaults doubleForKey:kFontSize];
    return [NSFont userFixedPitchFontOfSize:size];
}

@interface Document : NSDocument
@end

@implementation Document {
    NSString *_text;              // contents until the window exists
    NSData *_bytes;               // the file _text may point into, kept alive until then
    NSStringEncoding _encoding;
    BOOL _crlf;
    BOOL _bom;                    // UTF-8 file started with a byte-order mark
    NSTextView *_view;
}

- (instancetype)init {
    if ((self = [super init])) {
        _text = @"";
        _encoding = NSUTF8StringEncoding;
    }
    return self;
}

+ (BOOL)autosavesInPlace { return NO; }  // classic behaviour: nothing is saved until you ask

- (void)makeWindowControllers {
    // Reuse the last window size, not the position: new windows cascade.
    NSString *saved = [NSUserDefaults.standardUserDefaults stringForKey:kWindowSize];
    NSSize size = saved ? NSSizeFromString(saved) : NSMakeSize(700, 500);
    NSWindow *window = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, MAX(size.width, 200), MAX(size.height, 100))
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                            NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                    backing:NSBackingStoreBuffered
                      defer:YES];
    window.releasedWhenClosed = NO;
    window.animationBehavior = NSWindowAnimationBehaviorNone;  // appear instantly
    window.tabbingIdentifier = @"Teext";

    // Build a TextKit 1 view directly. +scrollableTextView makes a TextKit 2 view on
    // macOS 12+, which AppKit throws away and rebuilds as soon as layoutManager is used.
    NSTextStorage *storage = [NSTextStorage new];
    NSLayoutManager *layout = [NSLayoutManager new];
    layout.allowsNonContiguousLayout = YES;  // keeps big files fast
    [storage addLayoutManager:layout];
    NSTextContainer *container = [[NSTextContainer alloc] initWithSize:NSMakeSize(700, CGFLOAT_MAX)];
    [layout addTextContainer:container];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 700, 500)];
    scroll.hasVerticalScroller = YES;
    scroll.hasHorizontalScroller = YES;
    scroll.autohidesScrollers = YES;
    scroll.borderType = NSNoBorder;
    _view = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, scroll.contentSize.width, scroll.contentSize.height)
                                textContainer:container];
    _view.minSize = NSMakeSize(0, scroll.contentSize.height);
    _view.verticallyResizable = YES;
    scroll.documentView = _view;
    _view.delegate = (id<NSTextViewDelegate>)self;
    _view.richText = NO;
    _view.allowsUndo = YES;
    _view.usesFindBar = YES;
    _view.incrementalSearchingEnabled = YES;
    _view.automaticQuoteSubstitutionEnabled = NO;
    _view.automaticDashSubstitutionEnabled = NO;
    _view.automaticTextReplacementEnabled = NO;
    _view.automaticSpellingCorrectionEnabled = NO;
    _view.continuousSpellCheckingEnabled = NO;
    _view.smartInsertDeleteEnabled = NO;
    _view.textContainerInset = NSMakeSize(2, 4);
    _view.font = editorFont();
    _view.string = _text;
    _view.selectedRange = NSMakeRange(0, 0);
    _text = nil;
    _bytes = nil;

    window.contentView = scroll;
    [self applyViewSettings];
    [window center];
    [window makeFirstResponder:_view];

    NSWindowController *wc = [[NSWindowController alloc] initWithWindow:window];
    wc.shouldCascadeWindows = YES;
    [self addWindowController:wc];
    // allowsUndo registers edits here, which also drives the "edited" state.
    window.delegate = (id<NSWindowDelegate>)self;
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(applyViewSettings)
                                               name:kViewChanged
                                             object:nil];
}

- (void)windowDidEndLiveResize:(NSNotification *)n {
    NSWindow *w = n.object;
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromSize(w.contentLayoutRect.size)
                                            forKey:kWindowSize];
}

// Return keeps the current line's indentation.
- (BOOL)textView:(NSTextView *)tv doCommandBySelector:(SEL)sel {
    if (sel != @selector(insertNewline:)) return NO;
    NSString *s = tv.string;
    NSUInteger at = tv.selectedRange.location;
    NSRange line = [s lineRangeForRange:NSMakeRange(at, 0)];
    NSUInteger end = line.location;
    while (end < at && ([s characterAtIndex:end] == ' ' || [s characterAtIndex:end] == '\t')) end++;
    NSString *indent = [s substringWithRange:NSMakeRange(line.location, end - line.location)];
    [tv insertText:[@"\n" stringByAppendingString:indent] replacementRange:tv.selectedRange];
    return YES;
}

- (void)goToLine:(id)sender {
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Go to Line";
    [alert addButtonWithTitle:@"Go"];
    [alert addButtonWithTitle:@"Cancel"];
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.frame = NSMakeRect(0, 0, 200, 24);
    field.placeholderString = @"Line number";
    alert.accessoryView = field;
    alert.window.initialFirstResponder = field;
    [alert beginSheetModalForWindow:_view.window completionHandler:^(NSModalResponse r) {
        NSInteger target = field.integerValue;
        if (r != NSAlertFirstButtonReturn || target < 1) return;
        NSString *s = self->_view.string;
        NSUInteger start = 0, len = s.length;
        for (NSInteger n = 1; n < target && start < len; n++) {
            NSRange nl = [s rangeOfString:@"\n" options:NSLiteralSearch range:NSMakeRange(start, len - start)];
            if (nl.location == NSNotFound) break;
            start = NSMaxRange(nl);
        }
        NSRange line = [s lineRangeForRange:NSMakeRange(start, 0)];
        self->_view.selectedRange = NSMakeRange(line.location, 0);
        [self->_view scrollRangeToVisible:line];
        [self->_view showFindIndicatorForRange:line];
    }];
}

- (NSUndoManager *)windowWillReturnUndoManager:(NSWindow *)window { return self.undoManager; }

- (void)applyViewSettings {
    BOOL wrap = [NSUserDefaults.standardUserDefaults boolForKey:kWrap];
    NSScrollView *scroll = _view.enclosingScrollView;
    NSSize size = scroll.contentSize;
    _view.font = editorFont();
    _view.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    _view.horizontallyResizable = !wrap;
    _view.autoresizingMask = wrap ? NSViewWidthSizable : NSViewNotSizable;
    _view.textContainer.widthTracksTextView = wrap;
    _view.textContainer.containerSize = NSMakeSize(wrap ? size.width : CGFLOAT_MAX, CGFLOAT_MAX);
    if (wrap) [_view setFrameSize:NSMakeSize(size.width, _view.frame.size.height)];
    else [_view sizeToFit];
}

// Map the file rather than copying it into memory, then (for UTF-8) decode it in place.
// The text view keeps its own copy of the text, so for big files this avoids two other
// full-size copies, which malloc would keep cached after they're freed.
- (BOOL)readFromURL:(NSURL *)url ofType:(NSString *)type error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:error];
    return data && [self readFromData:data ofType:type error:error];
}

- (BOOL)readFromData:(NSData *)data ofType:(NSString *)type error:(NSError **)error {
    NSStringEncoding enc = NSUTF8StringEncoding;
    // Returns nil if the bytes aren't valid UTF-8. The string points into data.
    NSString *s = [[NSString alloc] initWithBytesNoCopy:(void *)data.bytes length:data.length
                                               encoding:enc freeWhenDone:NO];
    if (!s) {
        enc = [NSString stringEncodingForData:data
                              encodingOptions:@{NSStringEncodingDetectionAllowLossyKey: @NO}
                              convertedString:&s
                          usedLossyConversion:NULL];
    }
    if (!s || !enc) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain
                                                code:NSFileReadUnknownStringEncodingError
                                            userInfo:nil];
        return NO;
    }
    _encoding = enc;
    // Decoding drops a UTF-8 byte-order mark, so remember it and write it back on save.
    const unsigned char *b = data.bytes;
    _bom = enc == NSUTF8StringEncoding && data.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF;

    // Edit with LF; restore CRLF on save, but only if the file used it consistently.
    // Most files have no \r at all, so skip the work for them.
    _crlf = NO;
    if ([s rangeOfString:@"\r" options:NSLiteralSearch].location != NSNotFound) {
        NSString *lf = [s stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"
                                                       options:NSLiteralSearch range:NSMakeRange(0, s.length)];
        NSUInteger pairs = s.length - lf.length;
        NSUInteger newlines = 0, len = lf.length;
        unichar buf[4096];
        for (NSUInteger i = 0; i < len; i += 4096) {
            NSUInteger n = MIN(4096, len - i);
            [lf getCharacters:buf range:NSMakeRange(i, n)];
            for (NSUInteger j = 0; j < n; j++) newlines += buf[j] == '\n';
        }
        _crlf = pairs > 0 && pairs == newlines;
        if (_crlf) s = lf;
    }

    if (_view) _view.string = s;  // Revert To Saved: the view copies it now
    else { _text = s; _bytes = data; }
    return YES;
}

- (NSData *)dataOfType:(NSString *)type error:(NSError **)error {
    [_view breakUndoCoalescing];
    NSString *s = _view ? _view.string : _text;
    if (_crlf) {  // pasted text may already have CRLF: normalise it first
        s = [s stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"
                                            options:NSLiteralSearch range:NSMakeRange(0, s.length)];
        s = [s stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n"
                                            options:NSLiteralSearch range:NSMakeRange(0, s.length)];
    }
    NSData *data = [s dataUsingEncoding:_encoding];
    if (!data) {  // new characters don't fit the original encoding
        _encoding = NSUTF8StringEncoding;
        data = [s dataUsingEncoding:_encoding];
    }
    if (_bom && _encoding == NSUTF8StringEncoding && ![s hasPrefix:@"\uFEFF"]) {
        NSMutableData *withBOM = [NSMutableData dataWithBytes:"\xEF\xBB\xBF" length:3];
        [withBOM appendData:data];
        data = withBOM;
    }
    return data;
}

@end

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation AppDelegate

- (void)setSize:(CGFloat)size {
    [NSUserDefaults.standardUserDefaults setDouble:MAX(8, MIN(size, 96)) forKey:kFontSize];
    [NSNotificationCenter.defaultCenter postNotificationName:kViewChanged object:nil];
}
- (void)bigger:(id)sender { [self setSize:editorFont().pointSize + 1]; }
- (void)smaller:(id)sender { [self setSize:editorFont().pointSize - 1]; }
- (void)actualSize:(id)sender { [self setSize:kDefaultSize]; }

// New Tab: a new document in a tab of the front window.
- (void)newTab:(id)sender {
    NSWindow *front = NSApp.mainWindow;
    NSDocument *doc = [NSDocumentController.sharedDocumentController openUntitledDocumentAndDisplay:NO error:NULL];
    [doc makeWindowControllers];
    NSWindow *w = doc.windowControllers.firstObject.window;
    if (front && w) [front addTabbedWindow:w ordered:NSWindowAbove];
    [doc showWindows];
}

- (void)toggleWrap:(id)sender {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    [d setBool:![d boolForKey:kWrap] forKey:kWrap];
    [NSNotificationCenter.defaultCenter postNotificationName:kViewChanged object:nil];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(toggleWrap:))
        item.state = [NSUserDefaults.standardUserDefaults boolForKey:kWrap];
    return YES;
}

@end

static NSMenu *addMenu(NSMenu *bar, NSString *title) {
    NSMenuItem *item = [bar addItemWithTitle:title action:NULL keyEquivalent:@""];
    item.submenu = [[NSMenu alloc] initWithTitle:title];
    return item.submenu;
}

// An uppercase key means Shift is required.
static NSMenuItem *add(NSMenu *menu, NSString *title, SEL action, NSString *key) {
    return [menu addItemWithTitle:title action:action keyEquivalent:key];
}

static void buildMenus(void) {
    NSMenu *bar = [NSMenu new];

    NSMenu *app = addMenu(bar, @"Teext");
    add(app, @"About Teext", @selector(orderFrontStandardAboutPanel:), @"");
    [app addItem:NSMenuItem.separatorItem];
    add(app, @"Hide Teext", @selector(hide:), @"h");
    add(app, @"Quit Teext", @selector(terminate:), @"q");

    NSMenu *file = addMenu(bar, @"File");
    add(file, @"New", @selector(newDocument:), @"n");
    add(file, @"New Tab", @selector(newTab:), @"t");
    add(file, @"Open…", @selector(openDocument:), @"o");
    // AppKit fills a menu that holds a Clear Menu item with recent documents.
    NSMenu *recent = addMenu(file, @"Open Recent");
    add(recent, @"Clear Menu", @selector(clearRecentDocuments:), @"");
    [file addItem:NSMenuItem.separatorItem];
    add(file, @"Close", @selector(performClose:), @"w");
    add(file, @"Save", @selector(saveDocument:), @"s");
    add(file, @"Save As…", @selector(saveDocumentAs:), @"S");
    add(file, @"Revert to Saved", @selector(revertDocumentToSaved:), @"");
    [file addItem:NSMenuItem.separatorItem];
    add(file, @"Print…", @selector(print:), @"p");

    NSMenu *edit = addMenu(bar, @"Edit");
    add(edit, @"Undo", NSSelectorFromString(@"undo:"), @"z");
    add(edit, @"Redo", NSSelectorFromString(@"redo:"), @"Z");
    [edit addItem:NSMenuItem.separatorItem];
    add(edit, @"Cut", @selector(cut:), @"x");
    add(edit, @"Copy", @selector(copy:), @"c");
    add(edit, @"Paste", @selector(paste:), @"v");
    add(edit, @"Select All", @selector(selectAll:), @"a");
    [edit addItem:NSMenuItem.separatorItem];
    SEL find = @selector(performTextFinderAction:);
    add(edit, @"Find…", find, @"f").tag = NSTextFinderActionShowFindInterface;
    NSMenuItem *replace = add(edit, @"Find and Replace…", find, @"f");
    replace.tag = NSTextFinderActionShowReplaceInterface;
    replace.keyEquivalentModifierMask = NSEventModifierFlagCommand | NSEventModifierFlagOption;
    add(edit, @"Find Next", find, @"g").tag = NSTextFinderActionNextMatch;
    add(edit, @"Find Previous", find, @"G").tag = NSTextFinderActionPreviousMatch;
    add(edit, @"Go to Line…", @selector(goToLine:), @"l");

    NSMenu *view = addMenu(bar, @"View");
    add(view, @"Bigger", @selector(bigger:), @"+");
    NSMenuItem *alt = add(view, @"Bigger", @selector(bigger:), @"=");  // ⌘= without Shift
    alt.hidden = YES;
    alt.allowsKeyEquivalentWhenHidden = YES;
    add(view, @"Smaller", @selector(smaller:), @"-");
    add(view, @"Actual Size", @selector(actualSize:), @"0");
    [view addItem:NSMenuItem.separatorItem];
    add(view, @"Word Wrap", @selector(toggleWrap:), @"");

    NSMenu *window = addMenu(bar, @"Window");
    add(window, @"Minimize", @selector(performMiniaturize:), @"m");
    add(window, @"Zoom", @selector(performZoom:), @"");
    [window addItem:NSMenuItem.separatorItem];
    add(window, @"Show Previous Tab", @selector(selectPreviousTab:), @"{");
    add(window, @"Show Next Tab", @selector(selectNextTab:), @"}");
    add(window, @"Move Tab to New Window", @selector(moveTabToNewWindow:), @"");
    add(window, @"Merge All Windows", @selector(mergeAllWindows:), @"");

    NSApp.mainMenu = bar;
    NSApp.windowsMenu = window;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        [NSUserDefaults.standardUserDefaults registerDefaults:@{
            kFontSize: @(kDefaultSize),
            kWrap: @YES,
            @"NSQuitAlwaysKeepsWindows": @NO,  // don't restore old windows: faster start
        }];
        [NSApplication sharedApplication];
        static AppDelegate *delegate;
        delegate = [AppDelegate new];
        NSApp.delegate = delegate;
        NSApp.activationPolicy = NSApplicationActivationPolicyRegular;
        buildMenus();
        [NSApp run];
    }
    return 0;
}

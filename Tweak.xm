// AflatoonSuite — النسخة المصغّرة (v5.0.0): «الاوجود» + «تفكيك الحروف» فقط
// © حقوق أفلاطون (Aflatoon) وكردي — جميع الحقوق محفوظة
//
// dylib مستقل بدون Substrate / ElleKit.
// الواجهة: كرة عائمة ← منيو أسود/أزرق غامق فيه خياران فقط:
//   1) الاوجود: أداة عائمة (Number Sender) مربوطة بخانة دردشة اللعبة.
//   2) تفكيك الحروف: حسين ← ح س ي ن (على أي حقل كتابة داخل التطبيق).

#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#include <objc/runtime.h>
#include <objc/message.h>

#define AKSplitKey @"AKSplitLetters"   // NSUserDefaults: حالة «تفكيك الحروف»

// الاوجود (أداة عائمة): مُعرَّفة لاحقاً في الملف
static void DSAwjoodFloatShow(void);
static void DSAwjoodFloatHide(void);
static BOOL DSAwjoodFloatIsOn(void);

#pragma mark - UI theme (أسود + أزرق غامق)

enum { kBG = 0x02040A, kBG2 = 0x061126, kNavy = 0x0A1B45, kLine = 0x16346E,
       kBlue = 0x1F4FD8, kBlueLt = 0x5B93FF, kText = 0xE8EEFF, kDim = 0x7F90B8 };

static inline UIColor *DSHex(uint32_t h) {
    return [UIColor colorWithRed:((h >> 16) & 0xFF) / 255.0 green:((h >> 8) & 0xFF) / 255.0 blue:(h & 0xFF) / 255.0 alpha:1];
}
static UIFont *DSMono(CGFloat s, UIFontWeight w) { return [UIFont monospacedSystemFontOfSize:s weight:w]; }
static void DSGlow(CALayer *l, UIColor *c, CGFloat r) {
    l.shadowColor = c.CGColor; l.shadowOpacity = 0.9; l.shadowRadius = r; l.shadowOffset = CGSizeZero;
}
static UIImage *DSIcon(NSString *name, CGFloat pt) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightSemibold];
    return [UIImage systemImageNamed:name withConfiguration:cfg];
}

@interface DSGradView : UIView
@end
@implementation DSGradView
+ (Class)layerClass { return CAGradientLayer.class; }
@end

@interface DSPill : UILabel
@end
@implementation DSPill
- (void)drawTextInRect:(CGRect)r { [super drawTextInRect:UIEdgeInsetsInsetRect(r, UIEdgeInsetsMake(2, 7, 2, 7))]; }
- (CGSize)intrinsicContentSize { CGSize s = [super intrinsicContentSize]; return CGSizeMake(s.width + 14, s.height + 4); }
@end

static void DSPillSet(DSPill *p, BOOL on) {
    UIColor *c = on ? DSHex(kBlueLt) : DSHex(kDim);
    p.text = on ? @"ON" : @"OFF";
    p.font = DSMono(11, UIFontWeightBold); p.textColor = c; p.textAlignment = NSTextAlignmentCenter;
    p.backgroundColor = [c colorWithAlphaComponent:(on ? 0.22 : 0.12)];
    p.layer.cornerRadius = 7; p.layer.borderWidth = 0.8; p.layer.borderColor = [c colorWithAlphaComponent:0.7].CGColor;
    p.clipsToBounds = YES;
}

#pragma mark - الكيبورد: تفكيك الحروف

// يعمل على أي UITextField / UITextView داخل التطبيق المضيف (بما فيها كيبورد Unity)
// عبر اعتراض insertText: و deleteBackward. لا يمسّ شاشات الأداة نفسها ولا حقول كلمة السر.
static volatile BOOL gKbSplit = NO;   // تفكيك الحروف (حسين → ح س ي ن)
static BOOL gKbBusy = NO;             // حارس إعادة الدخول (الخيط الرئيسي فقط)

static BOOL DSKbIsLetter(NSString *cluster) {
    if (!cluster.length) return NO;
    return [NSCharacterSet.letterCharacterSet characterIsMember:[cluster characterAtIndex:0]];
}
static BOOL DSKbIsMark(NSString *cluster) {
    if (!cluster.length) return NO;
    return [NSCharacterSet.nonBaseCharacterSet characterIsMember:[cluster characterAtIndex:0]];
}

// النص قبل المؤشر (آخر n حرف)
static NSString *DSKbBefore(id<UITextInput> t, NSInteger n) {
    UITextRange *sel = t.selectedTextRange; if (!sel) return @"";
    UITextPosition *end = sel.start, *start = [t positionFromPosition:end offset:-n];
    if (!start) start = t.beginningOfDocument;
    UITextRange *r = [t textRangeFromPosition:start toPosition:end];
    return r ? ([t textInRange:r] ?: @"") : @"";
}

// الحقل مؤهل للتعديل؟ (ليس من نوافذ الأداة، ليس كلمة سر، تحديد فارغ، لا كتابة IME معلّقة)
static BOOL DSKbEligible(id t) {
    if (gKbBusy || !gKbSplit || ![NSThread isMainThread]) return NO;
    if (![t isKindOfClass:UIView.class]) return NO;
    UIWindow *w = ((UIView *)t).window;
    if (w && [NSStringFromClass(w.class) hasPrefix:@"DS"]) return NO;   // نوافذ الأداة نفسها
    if ([(id<UITextInputTraits>)t isSecureTextEntry]) return NO;
    UITextRange *sel = [(id<UITextInput>)t selectedTextRange];
    if (!sel || !sel.isEmpty) return NO;
    if ([(id<UITextInput>)t markedTextRange]) return NO;
    return YES;
}

// خطة الإدخال: احذف `del` حرفاً قبل المؤشر ثم أدخل `rep`
static BOOL DSKbPlanInsert(id t, NSString *text, NSUInteger *del, NSString **rep) {
    if (!text.length || !DSKbEligible(t)) return NO;
    __block BOOL hasLetter = NO;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *c, NSRange r, NSRange er, BOOL *stop) { if (DSKbIsLetter(c)) { hasLetter = YES; *stop = YES; } }];
    if (!hasLetter) return NO;
    NSString *before = DSKbBefore(t, 4);
    NSString *prev = nil;
    if (before.length) {
        NSRange lr = [before rangeOfComposedCharacterSequenceAtIndex:before.length - 1];
        prev = [before substringWithRange:lr];
    }
    __block BOOL prevLetterish = prev && (DSKbIsLetter(prev) || DSKbIsMark(prev));
    NSMutableString *out = [NSMutableString string];
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences
        usingBlock:^(NSString *c, NSRange r, NSRange er, BOOL *stop) {
        BOOL letter = DSKbIsLetter(c);
        if (letter && prevLetterish) [out appendString:@" "];
        [out appendString:c];
        prevLetterish = letter || DSKbIsMark(c);
    }];
    if ([out isEqualToString:text]) return NO;
    *del = 0; *rep = out;
    return YES;
}

// خطة الحذف: مسح حرف مفكّك يمسح مسافته أيضاً
static BOOL DSKbPlanDelete(id t, NSUInteger *del, NSString **rep) {
    if (!DSKbEligible(t)) return NO;
    NSString *before = DSKbBefore(t, 200);
    if (before.length >= 3) {
        NSUInteger n = before.length;
        NSString *l2 = [before substringWithRange:NSMakeRange(n - 1, 1)], *l1 = [before substringWithRange:NSMakeRange(n - 3, 1)];
        if ([before characterAtIndex:n - 2] == ' ' && DSKbIsLetter(l2) && DSKbIsLetter(l1)) { *del = 2; *rep = nil; return YES; }
    }
    return NO;
}

%group DSKeyboardHooks

%hook UITextField
- (void)insertText:(NSString *)text {
    NSUInteger del = 0; NSString *rep = nil;
    if (DSKbPlanInsert(self, text, &del, &rep)) {
        gKbBusy = YES;
        for (NSUInteger i = 0; i < del; i++) [self deleteBackward];
        gKbBusy = NO;
        %orig(rep);
    } else {
        %orig;
    }
}
- (void)deleteBackward {
    NSUInteger del = 0; NSString *rep = nil;
    if (DSKbPlanDelete(self, &del, &rep)) {
        gKbBusy = YES;
        for (NSUInteger i = 0; i < del; i++) %orig;
        if (rep.length) [self insertText:rep];
        gKbBusy = NO;
    } else {
        %orig;
    }
}
%end

%hook UITextView
- (void)insertText:(NSString *)text {
    NSUInteger del = 0; NSString *rep = nil;
    if (DSKbPlanInsert(self, text, &del, &rep)) {
        gKbBusy = YES;
        for (NSUInteger i = 0; i < del; i++) [self deleteBackward];
        gKbBusy = NO;
        %orig(rep);
    } else {
        %orig;
    }
}
- (void)deleteBackward {
    NSUInteger del = 0; NSString *rep = nil;
    if (DSKbPlanDelete(self, &del, &rep)) {
        gKbBusy = YES;
        for (NSUInteger i = 0; i < del; i++) %orig;
        if (rep.length) [self insertText:rep];
        gKbBusy = NO;
    } else {
        %orig;
    }
}
%end

%end

#pragma mark - أداة متصفح: Number Sender (HTML/JS كما سُلّم تماماً، بدون أي تعديل — base64 لتفادي أي التباس في الرموز)

static NSString *DSNumberSenderHTML(void) {
    NSString *b64 =
    @"DQo8IURPQ1RZUEUgaHRtbD4NCjxodG1sIGxhbmc9ImFyIiBkaXI9InJ0bCI+DQo8aGVhZD4NCjxtZXRhIGNoYXJzZXQ9IlVURi04Ij4NCjxtZXRhIG5hbWU9InZpZXdwb3J0IiBjb250ZW50PSJ3aWR0aD1kZXZpY2Utd2lkdGgsIGluaXRpYWwtc2NhbGU9MSI+DQo8bWV0YSBuYW1lPSJ0aGVtZS1jb2xvciIgY29udGVudD0iIzFlMjkzYiI+DQo8dGl0bGU+TnVtYmVyIFNlbmRlcjwvdGl0bGU+DQo8c3R5bGU+DQo6cm9vdHstLWJnOiNmMWY0Zjk7LS1kYXJrOiMxZTI5M2I7LS1ibHVlOiMzYjgyZjY7LS1ncmVlbjojMjJjNTVlOy0t"
    @"Z3JheTojOTRhM2I4Oy0tcmVkOiNlZjQ0NDQ7LS10ZXh0OiMxZTI5M2I7LS1tdXRlZDojNjQ3NDhifQ0KKntib3gtc2l6aW5nOmJvcmRlci1ib3h9DQpib2R5e21hcmdpbjowO2JhY2tncm91bmQ6dmFyKC0tYmcpO2ZvbnQtZmFtaWx5OkFyaWFsLCJTZWdvZSBVSSIsc2Fucy1zZXJpZjtjb2xvcjp2YXIoLS10ZXh0KTttaW4taGVpZ2h0OjEwMHZoO2Rpc3BsYXk6Z3JpZDtwbGFjZS1pdGVtczpjZW50ZXI7cGFkZGluZzoyMHB4fQ0KLmFwcHt3aWR0aDptaW4oNDAwcHgsMTAwJSk7YmFja2dyb3VuZDp2YXIoLS1iZyk7b3ZlcmZsb3c6"
    @"aGlkZGVufQ0KaGVhZGVye2hlaWdodDo3OXB4O2JhY2tncm91bmQ6dmFyKC0tZGFyayk7Ym9yZGVyLWJvdHRvbTozcHggc29saWQgdmFyKC0tYmx1ZSk7Y29sb3I6d2hpdGU7dGV4dC1hbGlnbjpjZW50ZXI7cGFkZGluZzoxMHB4fQ0KaGVhZGVyIGgxe2ZvbnQtc2l6ZToyNXB4O21hcmdpbjowIDAgNXB4fQ0KaGVhZGVyIHB7Zm9udC1zaXplOjEzcHg7Y29sb3I6I2E1YjRjODttYXJnaW46MH0NCm1haW57cGFkZGluZzoxM3B4IDIwcHggMH0NCi5zdGF0dXN7aGVpZ2h0OjY2cHg7YmFja2dyb3VuZDp3aGl0ZTtib3JkZXItcmFkaXVz"
    @"OjhweDtkaXNwbGF5OmdyaWQ7Z3JpZC10ZW1wbGF0ZS1jb2x1bW5zOjFmciAxZnI7YWxpZ24taXRlbXM6Y2VudGVyO21hcmdpbi1ib3R0b206MTJweH0NCi5zdGF0e3RleHQtYWxpZ246Y2VudGVyfQ0KLnN0YXQ6Zmlyc3QtY2hpbGR7Ym9yZGVyLWxlZnQ6MXB4IHNvbGlkICNlMmU4ZjB9DQouYmlne2ZvbnQtc2l6ZToyOHB4O2ZvbnQtd2VpZ2h0OmJvbGQ7Y29sb3I6dmFyKC0tYmx1ZSl9DQouc21hbGx7Zm9udC1zaXplOjEycHg7Y29sb3I6dmFyKC0tbXV0ZWQpO21hcmdpbi10b3A6M3B4fQ0KLnBpbGx7ZGlzcGxheTppbmxpbmUt"
    @"YmxvY2s7YmFja2dyb3VuZDp2YXIoLS1ncmF5KTtjb2xvcjp3aGl0ZTtib3JkZXItcmFkaXVzOjVweDtwYWRkaW5nOjdweCAxOHB4O2ZvbnQtd2VpZ2h0OmJvbGQ7Zm9udC1zaXplOjEzcHh9DQouc2VjdGlvbi10aXRsZXtmb250LXNpemU6MTRweDtmb250LXdlaWdodDpib2xkO21hcmdpbjoxM3B4IDAgOHB4fQ0KLnByZXNldC1saXN0e2hlaWdodDoxNTBweDtvdmVyZmxvdzphdXRvO2JhY2tncm91bmQ6d2hpdGU7Ym9yZGVyOjFweCBzb2xpZCAjZGJlMmVhO2JvcmRlci1yYWRpdXM6N3B4fQ0KLnByZXNldHtkaXNwbGF5OmdyaWQ7"
    @"Z3JpZC10ZW1wbGF0ZS1jb2x1bW5zOjFmciAxMDBweDtwYWRkaW5nOjhweCAxMXB4O2JvcmRlci1ib3R0b206MXB4IHNvbGlkICNlZGYwZjQ7Y3Vyc29yOnBvaW50ZXI7Zm9udC1zaXplOjEzcHh9DQoucHJlc2V0Omxhc3QtY2hpbGR7Ym9yZGVyOjB9DQoucHJlc2V0OmhvdmVye2JhY2tncm91bmQ6I2VmZjZmZn0NCi5wcmVzZXQuYWN0aXZle2JhY2tncm91bmQ6I2RiZWFmZTtjb2xvcjojMWQ0ZWQ4O2ZvbnQtd2VpZ2h0OmJvbGR9DQoucHJlc2V0IHNwYW46bGFzdC1jaGlsZHt0ZXh0LWFsaWduOmNlbnRlcn0NCi5jdXN0b217ZGlz"
    @"cGxheTpmbGV4O2dhcDoxMHB4O21hcmdpbi10b3A6OHB4fQ0KaW5wdXRbdHlwZT1udW1iZXJde3dpZHRoOjEyMHB4O2hlaWdodDozNnB4O2JvcmRlcjoxcHggc29saWQgI2NiZDVlMTtib3JkZXItcmFkaXVzOjZweDt0ZXh0LWFsaWduOmNlbnRlcjtmb250LXNpemU6MTVweDtiYWNrZ3JvdW5kOndoaXRlfQ0KYnV0dG9ue2JvcmRlcjowO2JvcmRlci1yYWRpdXM6NnB4O2N1cnNvcjpwb2ludGVyO2ZvbnQ6aW5oZXJpdH0NCi5hcHBseXtmbGV4OjE7YmFja2dyb3VuZDp2YXIoLS1ibHVlKTtjb2xvcjp3aGl0ZTtmb250LXdlaWdodDpi"
    @"b2xkfQ0KLmFwcGx5OmhvdmVye2JhY2tncm91bmQ6IzI1NjNlYn0NCi50b2dnbGUtcm93e2hlaWdodDo0OHB4O2JhY2tncm91bmQ6d2hpdGU7Ym9yZGVyLXJhZGl1czo4cHg7bWFyZ2luLXRvcDoxMHB4O3BhZGRpbmc6NnB4IDEycHg7ZGlzcGxheTpmbGV4O2FsaWduLWl0ZW1zOmNlbnRlcjtqdXN0aWZ5LWNvbnRlbnQ6c3BhY2UtYmV0d2VlbjtjdXJzb3I6cG9pbnRlcn0NCi50b2dnbGUtY29weXt0ZXh0LWFsaWduOnJpZ2h0fQ0KLnRvZ2dsZS1jb3B5IHN0cm9uZ3tkaXNwbGF5OmJsb2NrO2ZvbnQtc2l6ZToxM3B4fQ0KLnRvZ2ds"
    @"ZS1jb3B5IHNtYWxse2ZvbnQtc2l6ZToxMXB4O2NvbG9yOnZhcigtLW11dGVkKX0NCi5zd2l0Y2h7d2lkdGg6NDhweDtoZWlnaHQ6MjVweDtiYWNrZ3JvdW5kOnZhcigtLWdyYXkpO2JvcmRlci1yYWRpdXM6MjBweDtwb3NpdGlvbjpyZWxhdGl2ZTtmbGV4Om5vbmV9DQouc3dpdGNoOmFmdGVye2NvbnRlbnQ6IiI7cG9zaXRpb246YWJzb2x1dGU7d2lkdGg6MTlweDtoZWlnaHQ6MTlweDt0b3A6M3B4O3JpZ2h0OjNweDtiYWNrZ3JvdW5kOndoaXRlO2JvcmRlci1yYWRpdXM6NTAlO3RyYW5zaXRpb246LjE1c30NCi5zd2l0Y2gub257"
    @"YmFja2dyb3VuZDp2YXIoLS1ncmVlbil9DQouc3dpdGNoLm9uOmFmdGVye3JpZ2h0OjI2cHh9DQpmb290ZXJ7dGV4dC1hbGlnbjpjZW50ZXI7Y29sb3I6dmFyKC0tbXV0ZWQpO2ZvbnQtc2l6ZToxMXB4O3BhZGRpbmc6MTVweCAwIDEwcHh9DQpmb290ZXIgLmhpbnR7Zm9udC1zaXplOjEwcHg7Y29sb3I6Izk0YTNiODttYXJnaW4tdG9wOjRweH0NCi5wcmV2aWV3e21hcmdpbi10b3A6MTJweDtiYWNrZ3JvdW5kOndoaXRlO2JvcmRlci1yYWRpdXM6OHB4O3BhZGRpbmc6MTBweH0NCi5wcmV2aWV3IGxhYmVse2ZvbnQtc2l6ZToxMnB4"
    @"O2NvbG9yOnZhcigtLW11dGVkKX0NCi5wcmV2aWV3LXZhbHVle2ZvbnQtc2l6ZToxOXB4O2xldHRlci1zcGFjaW5nOjJweDtkaXJlY3Rpb246bHRyO3RleHQtYWxpZ246Y2VudGVyO21pbi1oZWlnaHQ6MjVweDttYXJnaW46NnB4IDA7d29yZC1icmVhazpicmVhay1hbGx9DQouYWN0aW9uc3tkaXNwbGF5OmZsZXg7Z2FwOjhweH0NCi5hY3Rpb25zIGJ1dHRvbntoZWlnaHQ6MzZweDtmbGV4OjE7Zm9udC13ZWlnaHQ6Ym9sZH0NCi5zZW5ke2JhY2tncm91bmQ6dmFyKC0tZ3JlZW4pO2NvbG9yOndoaXRlfQ0KLmNsZWFye2JhY2tncm91"
    @"bmQ6I2UyZThmMDtjb2xvcjp2YXIoLS1kYXJrKX0NCi5ub3Rle2ZvbnQtc2l6ZToxMXB4O2NvbG9yOnZhcigtLW11dGVkKTtsaW5lLWhlaWdodDoxLjY7bWFyZ2luOjEwcHggMCAwfQ0KI3RvYXN0e3Bvc2l0aW9uOmZpeGVkO2JvdHRvbToxOHB4O2xlZnQ6NTAlO3RyYW5zZm9ybTp0cmFuc2xhdGVYKC01MCUpO2JhY2tncm91bmQ6dmFyKC0tZGFyayk7Y29sb3I6d2hpdGU7cGFkZGluZzo5cHggMTVweDtib3JkZXItcmFkaXVzOjdweDtmb250LXNpemU6MTJweDtvcGFjaXR5OjA7cG9pbnRlci1ldmVudHM6bm9uZTt0cmFuc2l0aW9u"
    @"Om9wYWNpdHkgLjJzfQ0KI3RvYXN0LnNob3d7b3BhY2l0eToxfQ0KPC9zdHlsZT4NCjwvaGVhZD4NCjxib2R5Pg0KPGRpdiBjbGFzcz0iYXBwIj4NCjxoZWFkZXI+PGgxPk51bWJlciBTZW5kZXI8L2gxPjxwPtmF2LHYs9mEINin2YTYo9ix2YLYp9mFINin2YTYqtmE2YLYp9im2Yo8L3A+PC9oZWFkZXI+DQo8bWFpbj4NCjxzZWN0aW9uIGNsYXNzPSJzdGF0dXMiPg0KPGRpdiBjbGFzcz0ic3RhdCI+PGRpdiBjbGFzcz0iYmlnIiBpZD0ibGVuZ3RoVmlldyI+MTI8L2Rpdj48ZGl2IGNsYXNzPSJzbWFsbCI+2LnYr9ivINin2YTYrtin"
    @"2YbYp9iqPC9kaXY+PC9kaXY+DQo8ZGl2IGNsYXNzPSJzdGF0Ij48ZGl2IGNsYXNzPSJwaWxsIiBpZD0ic3RhdGVQaWxsIj7Zhdiq2YjZgtmBPC9kaXY+PGRpdiBjbGFzcz0ic21hbGwiPtin2YTYrdin2YTYqTwvZGl2PjwvZGl2Pg0KPC9zZWN0aW9uPg0KDQo8ZGl2IGNsYXNzPSJzZWN0aW9uLXRpdGxlIj7Yp9mE2K7Zitin2LHYp9iqINin2YTYrNin2YfYstipPC9kaXY+DQo8ZGl2IGNsYXNzPSJwcmVzZXQtbGlzdCIgaWQ9InByZXNldExpc3QiPjwvZGl2Pg0KDQo8ZGl2IGNsYXNzPSJzZWN0aW9uLXRpdGxlIj7Yudiv2K8g2YXY"
    @"rti12LU8L2Rpdj4NCjxkaXYgY2xhc3M9ImN1c3RvbSI+DQo8aW5wdXQgaWQ9Imxlbmd0aElucHV0IiB0eXBlPSJudW1iZXIiIG1pbj0iMSIgbWF4PSIxMDAiIHZhbHVlPSIxMiI+DQo8YnV0dG9uIGNsYXNzPSJhcHBseSIgaWQ9ImFwcGx5QnRuIj7Yqti32KjZitmCPC9idXR0b24+DQo8L2Rpdj4NCg0KPGRpdiBjbGFzcz0idG9nZ2xlLXJvdyIgaWQ9ImVuYWJsZVJvdyIgcm9sZT0iYnV0dG9uIiB0YWJpbmRleD0iMCI+DQo8ZGl2IGNsYXNzPSJ0b2dnbGUtY29weSI+PHN0cm9uZz7YqtmB2LnZitmEINin2YTYpdix2LPYp9mEINin"
    @"2YTYqtmE2YLYp9im2Yo8L3N0cm9uZz48c21hbGw+2KXYr9iu2KfZhCDYqtmE2YLYp9im2Yog2LnZhtivINin2YPYqtmF2KfZhCDYp9mE2KPYsdmC2KfZhTwvc21hbGw+PC9kaXY+DQo8ZGl2IGNsYXNzPSJzd2l0Y2giIGlkPSJlbmFibGVTd2l0Y2giPjwvZGl2Pg0KPC9kaXY+DQoNCjxkaXYgY2xhc3M9InRvZ2dsZS1yb3ciIGlkPSJtb3VzZVJvdyIgcm9sZT0iYnV0dG9uIiB0YWJpbmRleD0iMCI+DQo8ZGl2IGNsYXNzPSJ0b2dnbGUtY29weSI+PHN0cm9uZz7Ytti62Lcg2KfZhNmF2KfZiNizINi52YbYryDYp9mE2KfZg9iq2YXY"
    @"p9mEPC9zdHJvbmc+PHNtYWxsPtil2LHYs9in2YQg2KfZhNix2YLZhSDYq9mFINiq2YbZgdmK2LAg2YbZgtix2Kkg2K/Yp9iu2YQg2KfZhNi12YHYrdipPC9zbWFsbD48L2Rpdj4NCjxkaXYgY2xhc3M9InN3aXRjaCIgaWQ9Im1vdXNlU3dpdGNoIj48L2Rpdj4NCjwvZGl2Pg0KDQo8c2VjdGlvbiBjbGFzcz0icHJldmlldyI+DQo8bGFiZWwgZm9yPSJudW1iZXJJbnB1dCI+2KzYsdmR2Kgg2KXYr9iu2KfZhCDYp9mE2KPYsdmC2KfZhSDZh9mG2Kc8L2xhYmVsPg0KPGlucHV0IGlkPSJudW1iZXJJbnB1dCIgdHlwZT0idGV4dCIgaW5w"
    @"dXRtb2RlPSJudW1lcmljIiBhdXRvY29tcGxldGU9Im9mZiIgcGxhY2Vob2xkZXI9Itin2YPYqtioINin2YTYo9ix2YLYp9mFLi4uIiBzdHlsZT0id2lkdGg6MTAwJTtoZWlnaHQ6MzhweDttYXJnaW4tdG9wOjdweDt0ZXh0LWFsaWduOmxlZnQ7ZGlyZWN0aW9uOmx0cjtwYWRkaW5nOjAgMTBweCI+DQo8ZGl2IGNsYXNzPSJzbWFsbCIgc3R5bGU9InRleHQtYWxpZ246Y2VudGVyO21hcmdpbi10b3A6N3B4Ij7Yp9mE2LnYr9ivINin2YTYrdin2YTZijogPGIgaWQ9ImNvdW50VmlldyI+MDwvYj48L2Rpdj4NCjxkaXYgY2xhc3M9ImFj"
    @"dGlvbnMiIHN0eWxlPSJtYXJnaW4tdG9wOjlweCI+DQo8YnV0dG9uIGNsYXNzPSJzZW5kIiBpZD0ic2VuZEJ0biI+2KXYsdiz2KfZhCDYp9mE2KLZhjwvYnV0dG9uPg0KPGJ1dHRvbiBjbGFzcz0iY2xlYXIiIGlkPSJjbGVhckJ0biI+2YXYs9itPC9idXR0b24+DQo8L2Rpdj4NCjxwIGNsYXNzPSJub3RlIj7Yqti52YXZhCDZh9iw2Ycg2KfZhNmG2LPYrtipINiv2KfYrtmEINi12YHYrdipINin2YTZhdiq2LXZgditINmB2YLYty4g2YTYpyDZitmF2YPZhiDZhNi12YHYrdipIEphdmFTY3JpcHQg2LnYp9iv2YrYqSDYp9mE2KrYrdmD"
    @"2YUg2KjZhNmI2K3YqSDYp9mE2YXZgdin2KrZititINij2Ygg2KfZhNmG2YLYsSDZgdmKINin2YTYqti32KjZitmC2KfYqiDYp9mE2KPYrtix2YkuPC9wPg0KPC9zZWN0aW9uPg0KPC9tYWluPg0KPGZvb3Rlcj5OdW1iZXIgU2VuZGVyPGRpdiBjbGFzcz0iaGludCI+SmF2YVNjcmlwdDwvZGl2PjwvZm9vdGVyPg0KPC9kaXY+DQoNCjxkaXYgaWQ9InRvYXN0Ij48L2Rpdj4NCg0KPHNjcmlwdD4NCiJ1c2Ugc3RyaWN0IjsNCg0KY29uc3QgJCA9IGlkID0+IGRvY3VtZW50LmdldEVsZW1lbnRCeUlkKGlkKTsNCg0KbGV0IHRhcmdldExl"
    @"bmd0aCA9IDEyOw0KbGV0IGVuYWJsZWQgPSBmYWxzZTsNCmxldCBtb3VzZUVuYWJsZWQgPSBmYWxzZTsNCmxldCBkaWdpdHMgPSAiIjsNCg0KY29uc3QgcHJlc2V0cyA9IFsNClsi2LnYtNix2KfYqiIsMl0sWyLZhdim2KfYqiIsM10sWyLYotmE2KfZgSIsNF0sDQpbIti52LTYsdin2Kog2KfZhNii2YTYp9mBIiw1XSxbItmF2KbYp9iqINin2YTYotmE2KfZgSIsNl0sDQpbItmF2YTZitmI2YYiLDddLFsi2LnYtNix2Kkg2YXZhNin2YrZitmGIiw4XSxbItmF2KbYqSDZhdmE2YrZiNmGIiw5XSwNClsi2YXZhNmK2KfYsSIsMTBdLFsi"
    @"2LnYtNix2Kkg2YXZhNmK2KfYsdin2KoiLDExXSxbItmF2KbYqSDZhdmE2YrYp9ixIiwxMl0sDQpbItiq2LHZitmE2YrZiNmGIiwxM10sWyLYudi02LHYqSDYqtix2YrZhNmK2YjZhtin2KoiLDE0XSwNClsi2YXYptipINiq2LHZitmE2YrZiNmGIiwxNV0sWyLZg9mI2KfYr9ix2YrZhNmK2YjZhiIsMTZdLA0KWyLZg9mI2YrZhtiq2YTZitmI2YYiLDE5XSxbItiz2YPYs9iq2YTZitmI2YYiLDIyXQ0KXTsNCg0KZnVuY3Rpb24gc2hvd1RvYXN0KG1lc3NhZ2Upew0KY29uc3QgdG9hc3Q9JCgidG9hc3QiKTsNCnRvYXN0LnRleHRDb250"
    @"ZW50PW1lc3NhZ2U7DQp0b2FzdC5jbGFzc0xpc3QuYWRkKCJzaG93Iik7DQpjbGVhclRpbWVvdXQoc2hvd1RvYXN0LnRpbWVyKTsNCnNob3dUb2FzdC50aW1lcj1zZXRUaW1lb3V0KCgpPT50b2FzdC5jbGFzc0xpc3QucmVtb3ZlKCJzaG93IiksMTcwMCk7DQp9DQoNCmZ1bmN0aW9uIHJlbmRlclByZXNldHMoKXsNCiQoInByZXNldExpc3QiKS5pbm5lckhUTUw9IiI7DQpwcmVzZXRzLmZvckVhY2goKFtuYW1lLGNvdW50XSk9PnsNCmNvbnN0IHJvdz1kb2N1bWVudC5jcmVhdGVFbGVtZW50KCJkaXYiKTsNCnJvdy5jbGFzc05hbWU9"
    @"InByZXNldCIrKGNvdW50PT09dGFyZ2V0TGVuZ3RoPyIgYWN0aXZlIjoiIik7DQpjb25zdCB0aXRsZT1kb2N1bWVudC5jcmVhdGVFbGVtZW50KCJzcGFuIik7DQpjb25zdCBudW1iZXI9ZG9jdW1lbnQuY3JlYXRlRWxlbWVudCgic3BhbiIpOw0KdGl0bGUudGV4dENvbnRlbnQ9bmFtZTsNCm51bWJlci50ZXh0Q29udGVudD1jb3VudCsiINiu2KfZhtipIjsNCnJvdy5hcHBlbmQodGl0bGUsbnVtYmVyKTsNCnJvdy5hZGRFdmVudExpc3RlbmVyKCJjbGljayIsKCk9PnNldExlbmd0aChjb3VudCkpOw0KJCgicHJlc2V0TGlzdCIpLmFw"
    @"cGVuZENoaWxkKHJvdyk7DQp9KTsNCn0NCg0KZnVuY3Rpb24gc2V0TGVuZ3RoKHZhbHVlKXsNCmNvbnN0IG49TnVtYmVyKHZhbHVlKTsNCmlmKCFOdW1iZXIuaXNJbnRlZ2VyKG4pfHxuPDF8fG4+MTAwKXsNCnNob3dUb2FzdCgi2KPYr9iu2YQg2LnYr9iv2YvYpyDZhdmGIDEg2KXZhNmJIDEwMCIpOw0KcmV0dXJuOw0KfQ0KdGFyZ2V0TGVuZ3RoPW47DQpkaWdpdHM9IiI7DQokKCJsZW5ndGhJbnB1dCIpLnZhbHVlPW47DQokKCJsZW5ndGhWaWV3IikudGV4dENvbnRlbnQ9bjsNCiQoIm51bWJlcklucHV0IikudmFsdWU9IiI7DQp1"
    @"cGRhdGVDb3VudCgpOw0KcmVuZGVyUHJlc2V0cygpOw0KfQ0KDQpmdW5jdGlvbiB1cGRhdGVDb3VudCgpew0KJCgiY291bnRWaWV3IikudGV4dENvbnRlbnQ9ZGlnaXRzLmxlbmd0aDsNCn0NCg0KZnVuY3Rpb24gdXBkYXRlU3RhdHVzKCl7DQokKCJlbmFibGVTd2l0Y2giKS5jbGFzc0xpc3QudG9nZ2xlKCJvbiIsZW5hYmxlZCk7DQokKCJtb3VzZVN3aXRjaCIpLmNsYXNzTGlzdC50b2dnbGUoIm9uIixtb3VzZUVuYWJsZWQpOw0KJCgic3RhdGVQaWxsIikudGV4dENvbnRlbnQ9ZW5hYmxlZD8obW91c2VFbmFibGVkPyLZiti52YXZ"
    @"hCDZhdi5INin2YTZhtmC2LEiOiLZiti52YXZhCIpOiLZhdiq2YjZgtmBIjsNCiQoInN0YXRlUGlsbCIpLnN0eWxlLmJhY2tncm91bmQ9ZW5hYmxlZD8idmFyKC0tZ3JlZW4pIjoidmFyKC0tZ3JheSkiOw0KfQ0KDQpmdW5jdGlvbiB0b2dnbGVFbmFibGVkKCl7DQplbmFibGVkPSFlbmFibGVkOw0KZGlnaXRzPSIiOw0KdXBkYXRlQ291bnQoKTsNCnVwZGF0ZVN0YXR1cygpOw0KfQ0KDQpmdW5jdGlvbiB0b2dnbGVNb3VzZSgpew0KbW91c2VFbmFibGVkPSFtb3VzZUVuYWJsZWQ7DQp1cGRhdGVTdGF0dXMoKTsNCn0NCg0KZnVuY3Rp"
    @"b24gZGVsaXZlcih2YWx1ZSl7DQpjb25zdCBmaWVsZD0kKCJudW1iZXJJbnB1dCIpOw0KZmllbGQudmFsdWU9dmFsdWU7DQoNCmZpZWxkLmRpc3BhdGNoRXZlbnQobmV3IEN1c3RvbUV2ZW50KCJudW1iZXItc2VudCIsew0KYnViYmxlczp0cnVlLA0KZGV0YWlsOnsNCnZhbHVlLA0KYWN0aW9uOm1vdXNlRW5hYmxlZD8iY2xpY2siOiJlbnRlciINCn0NCn0pKTsNCg0KaWYobW91c2VFbmFibGVkKXsNCmZpZWxkLmRpc3BhdGNoRXZlbnQobmV3IE1vdXNlRXZlbnQoImNsaWNrIix7YnViYmxlczp0cnVlfSkpOw0KfWVsc2V7DQpmaWVs"
    @"ZC5kaXNwYXRjaEV2ZW50KG5ldyBLZXlib2FyZEV2ZW50KCJrZXlkb3duIix7DQprZXk6IkVudGVyIixjb2RlOiJFbnRlciIsYnViYmxlczp0cnVlDQp9KSk7DQpmaWVsZC5kaXNwYXRjaEV2ZW50KG5ldyBLZXlib2FyZEV2ZW50KCJrZXl1cCIsew0Ka2V5OiJFbnRlciIsY29kZToiRW50ZXIiLGJ1YmJsZXM6dHJ1ZQ0KfSkpOw0KfQ0KDQpzaG93VG9hc3QobW91c2VFbmFibGVkPw0KItiq2YUg2KfZhNil2LHYs9in2YQg2YjYqtmG2YHZitiwINmG2YLYsdipINiv2KfYrtmEINin2YTYtdmB2K3YqSI6DQoi2KrZhSDYp9mE2KXYsdiz"
    @"2KfZhCDYr9in2K7ZhCDYp9mE2LXZgdit2KkiKTsNCn0NCg0KZnVuY3Rpb24gcHJvY2Vzc0lucHV0KHJhdyl7DQpjb25zdCBvbmx5RGlnaXRzPXJhdy5yZXBsYWNlKC9bXjAtOV0vZywiIik7DQoNCmlmKCFlbmFibGVkKXsNCmRpZ2l0cz1vbmx5RGlnaXRzLnNsaWNlKC10YXJnZXRMZW5ndGgpOw0KdXBkYXRlQ291bnQoKTsNCnJldHVybjsNCn0NCg0KZGlnaXRzPW9ubHlEaWdpdHMuc2xpY2UoLXRhcmdldExlbmd0aCk7DQp1cGRhdGVDb3VudCgpOw0KDQppZihkaWdpdHMubGVuZ3RoPj10YXJnZXRMZW5ndGgpew0KY29uc3QgY29t"
    @"cGxldGVkPWRpZ2l0czsNCmRpZ2l0cz0iIjsNCnVwZGF0ZUNvdW50KCk7DQpkZWxpdmVyKGNvbXBsZXRlZCk7DQp9DQp9DQoNCiQoImFwcGx5QnRuIikuYWRkRXZlbnRMaXN0ZW5lcigiY2xpY2siLCgpPT57DQpzZXRMZW5ndGgoJCgibGVuZ3RoSW5wdXQiKS52YWx1ZSk7DQp9KTsNCg0KJCgibGVuZ3RoSW5wdXQiKS5hZGRFdmVudExpc3RlbmVyKCJrZXlkb3duIixlPT57DQppZihlLmtleT09PSJFbnRlciIpc2V0TGVuZ3RoKCQoImxlbmd0aElucHV0IikudmFsdWUpOw0KfSk7DQoNCiQoImVuYWJsZVJvdyIpLmFkZEV2ZW50TGlz"
    @"dGVuZXIoImNsaWNrIix0b2dnbGVFbmFibGVkKTsNCiQoImVuYWJsZVJvdyIpLmFkZEV2ZW50TGlzdGVuZXIoImtleWRvd24iLGU9PnsNCmlmKGUua2V5PT09IkVudGVyInx8ZS5rZXk9PT0iICIpdG9nZ2xlRW5hYmxlZCgpOw0KfSk7DQoNCiQoIm1vdXNlUm93IikuYWRkRXZlbnRMaXN0ZW5lcigiY2xpY2siLHRvZ2dsZU1vdXNlKTsNCiQoIm1vdXNlUm93IikuYWRkRXZlbnRMaXN0ZW5lcigia2V5ZG93biIsZT0+ew0KaWYoZS5rZXk9PT0iRW50ZXIifHxlLmtleT09PSIgIil0b2dnbGVNb3VzZSgpOw0KfSk7DQoNCiQoIm51bWJl"
    @"cklucHV0IikuYWRkRXZlbnRMaXN0ZW5lcigiaW5wdXQiLGU9PnsNCnByb2Nlc3NJbnB1dChlLnRhcmdldC52YWx1ZSk7DQp9KTsNCg0KJCgibnVtYmVySW5wdXQiKS5hZGRFdmVudExpc3RlbmVyKCJrZXlkb3duIixlPT57DQppZihlLmtleT09PSJCYWNrc3BhY2UiKXsNCmRpZ2l0cz1kaWdpdHMuc2xpY2UoMCwtMSk7DQp1cGRhdGVDb3VudCgpOw0KfWVsc2UgaWYoZS5rZXk9PT0iRGVsZXRlInx8ZS5rZXk9PT0iRW50ZXIiKXsNCmRpZ2l0cz0iIjsNCnVwZGF0ZUNvdW50KCk7DQp9DQp9KTsNCg0KJCgic2VuZEJ0biIpLmFkZEV2"
    @"ZW50TGlzdGVuZXIoImNsaWNrIiwoKT0+ew0KY29uc3QgdmFsdWU9JCgibnVtYmVySW5wdXQiKS52YWx1ZS5yZXBsYWNlKC9bXjAtOV0vZywiIik7DQppZighdmFsdWUpcmV0dXJuIHNob3dUb2FzdCgi2YTYpyDYqtmI2KzYryDYo9ix2YLYp9mFINmE2KXYsdiz2KfZhNmH2KciKTsNCmRlbGl2ZXIodmFsdWUpOw0KfSk7DQoNCiQoImNsZWFyQnRuIikuYWRkRXZlbnRMaXN0ZW5lcigiY2xpY2siLCgpPT57DQpkaWdpdHM9IiI7DQokKCJudW1iZXJJbnB1dCIpLnZhbHVlPSIiOw0KdXBkYXRlQ291bnQoKTsNCn0pOw0KDQpyZW5kZXJQ"
    @"cmVzZXRzKCk7DQp1cGRhdGVTdGF0dXMoKTsNCjwvc2NyaXB0Pg0KPC9ib2R5Pg0KPC9odG1sPg0K";
    NSData *d = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : @"";
}


#pragma mark - الاوجود: سكربت Number Sender (HTML/JS بدون أي تعديل) + ربطه بخانة الدردشة داخل اللعبة
// الصفحة نفسها لا تتغير. الجسر في الجهة الأصلية (native):
//  • كل ما تكتبه في خانة دردشة اللعبة يُنسخ لخانة الصفحة (numberInput) فيعدّ سكربتك الأرقام ويقرر الاكتمال.
//  • عند الاكتمال تُطلق الصفحة حدث number-sent → نكتب الرقم في خانة اللعبة ونضغط إرسال (YLRoomInputView أو زر إرسال/Return).
// الصفحة تبقى حيّة في الخلفية بعد الإغلاق؛ إعداداتها (عدد الخانات/التفعيل) تُضبط من واجهة «الاوجود» وتبقى طوال تشغيل اللعبة.

static UIWindow *DSAwjoodGameWindow(void) {
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows)
            if (!w.hidden && ![NSStringFromClass(w.class) hasPrefix:@"DS"]) return w;
    }
    return nil;
}

static NSString *DSAwjoodTextOf(UIView *v) {
    if ([v isKindOfClass:[UITextView class]]) return ((UITextView *)v).text;
    if ([v isKindOfClass:[UITextField class]]) return ((UITextField *)v).text;
    return nil;
}

static NSString *DSAwjoodJSString(NSString *str) {   // سلسلة JS آمنة (JSON)
    NSData *d = [NSJSONSerialization dataWithJSONObject:@[str ?: @""] options:0 error:nil];
    NSString *arr = d ? [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] : @"[\"\"]";
    return [arr substringWithRange:NSMakeRange(1, arr.length - 2)];
}

static UIButton *DSAwjoodFindSendButton(UIView *root, int depth) {
    if (depth > 6) return nil;
    for (UIView *v in root.subviews) {
        if ([v isKindOfClass:[UIButton class]]) {
            UIButton *b = (UIButton *)v;
            NSString *t = [[NSString stringWithFormat:@"%@ %@ %@", [b titleForState:UIControlStateNormal] ?: @"", b.accessibilityLabel ?: @"", b.accessibilityIdentifier ?: @""] lowercaseString];
            if (!b.hidden && b.enabled && ([t containsString:@"send"] || [t containsString:@"إرسال"] || [t containsString:@"ارسال"])) return b;
        }
        UIButton *r = DSAwjoodFindSendButton(v, depth + 1);
        if (r) return r;
    }
    return nil;
}

static UIView *DSAwjoodFindRoomInput(UIView *root, int depth) {   // YLRoomInputView داخل نافذة اللعبة
    if (depth > 40) return nil;
    if ([NSStringFromClass(root.class) containsString:@"YLRoomInputView"]) return root;
    for (UIView *v in root.subviews) {
        UIView *r = DSAwjoodFindRoomInput(v, depth + 1);
        if (r) return r;
    }
    return nil;
}

@interface DSAwjood : NSObject <WKScriptMessageHandler>
+ (instancetype)shared;
- (WKWebView *)webView;
- (void)parkWebView;
@property (nonatomic) BOOL active;   // الجسر (دردشة اللعبة ⇄ الصفحة) يعمل فقط أثناء ظهور الأداة العائمة
@end

@implementation DSAwjood {
    WKWebView *_wv;
    __weak UIView *_lastInput;
    BOOL _sending;
    NSInteger _length;   // عدد الخانات كما في الصفحة (يُزامَن منها)
    BOOL _enabled;       // «تفعيل الإرسال التلقائي» كما في الصفحة (يُزامَن منها)
}

+ (instancetype)shared {
    static DSAwjood *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [DSAwjood new]; });
    return s;
}

- (WKWebView *)webView {
    if (_wv) return _wv;
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    // سكربت لصق منفصل (لا يغيّر الصفحة): يراقب عدد الخانات وحالة التفعيل ويبلّغهما، ويبلّغ حدث number-sent
    NSString *glue = @"(function(){var P=window.webkit.messageHandlers.dsNumberSent;"
        "function st(){var L=parseInt((document.getElementById('lengthView')||{}).textContent,10)||0;"
        "var E=!!(document.getElementById('enableSwitch')&&document.getElementById('enableSwitch').classList.contains('on'));"
        "return {type:'state',length:L,enabled:E};}"
        "function post(){P.postMessage(st());}"
        "var o=new MutationObserver(post);"
        "['lengthView','enableSwitch','mouseSwitch'].forEach(function(id){var n=document.getElementById(id);"
        "if(n)o.observe(n,{attributes:true,childList:true,characterData:true,subtree:true});});post();"
        "var f=document.getElementById('numberInput');if(!f)return;"
        "f.addEventListener('number-sent',function(e){P.postMessage({value:String(e.detail.value),action:String(e.detail.action)});});})();";
    WKUserScript *us = [[WKUserScript alloc] initWithSource:glue injectionTime:WKUserScriptInjectionTimeAtDocumentEnd forMainFrameOnly:YES];
    [cfg.userContentController addUserScript:us];
    [cfg.userContentController addScriptMessageHandler:self name:@"dsNumberSent"];
    _wv = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 10, 10) configuration:cfg];
    _wv.scrollView.bounces = NO;
    [_wv loadHTMLString:DSNumberSenderHTML() baseURL:nil];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(textChanged:) name:UITextViewTextDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(textChanged:) name:UITextFieldTextDidChangeNotification object:nil];
    return _wv;
}

- (void)parkWebView {   // يبقى حياً بحجم 1×1 داخل نافذة اللعبة حتى يستمر الجسر بالعمل
    if (!_wv) return;
    [_wv removeFromSuperview];
    _wv.transform = CGAffineTransformIdentity;
    _wv.layer.anchorPoint = CGPointMake(0.5, 0.5);
    _wv.translatesAutoresizingMaskIntoConstraints = YES;
    _wv.frame = CGRectMake(0, 0, 1, 1);
    _wv.alpha = 0.01; _wv.userInteractionEnabled = NO;
    [DSAwjoodGameWindow() addSubview:_wv];
}

- (void)textChanged:(NSNotification *)n {   // خانة دردشة اللعبة: العدّ والإرسال فوراً بدون المرور بالصفحة
    UIView *v = n.object;
    if (!_wv || !self.active || _sending || ![v isKindOfClass:[UIView class]]) return;
    NSString *t = DSAwjoodTextOf(v);
    if (!t || !v.window || [NSStringFromClass(v.window.class) hasPrefix:@"DS"]) return;   // لا نلتقط حقول المنيو
    _lastInput = v;
    if (_enabled && _length > 0) {
        NSMutableString *digits = [NSMutableString string];   // نفس منطق الصفحة: أرقام فقط، آخر N خانة
        for (NSUInteger i = 0; i < t.length; i++) { unichar c = [t characterAtIndex:i]; if (c >= '0' && c <= '9') [digits appendFormat:@"%C", c]; }
        if ((NSInteger)digits.length >= _length) {
            NSString *value = [digits substringFromIndex:digits.length - _length];
            __weak UIView *wv = v;
            dispatch_async(dispatch_get_main_queue(), ^{ UIView *vv = wv; if (vv) [self deliver:value to:vv]; });   // نفس اللحظة تقريباً (الدورة التالية فقط)
            return;
        }
    }
    NSString *js = [NSString stringWithFormat:@"(function(){var f=document.getElementById('numberInput');if(!f)return;"
                    "f.value=%@;f.dispatchEvent(new Event('input',{bubbles:true}));})();", DSAwjoodJSString(t)];
    [_wv evaluateJavaScript:js completionHandler:nil];   // للعرض فقط (عدّاد الصفحة)
}

- (void)deliver:(NSString *)value to:(UIView *)v {   // يكتب الرقم في خانة اللعبة ويضغط إرسال
    if (_sending) return;
    _sending = YES;
    if ([v isKindOfClass:[UITextView class]]) {
        UITextView *tv = (UITextView *)v; tv.text = value;
        if ([tv.delegate respondsToSelector:@selector(textViewDidChange:)]) [tv.delegate textViewDidChange:tv];
    } else if ([v isKindOfClass:[UITextField class]]) {
        UITextField *tf = (UITextField *)v; tf.text = value;
        [tf sendActionsForControlEvents:UIControlEventEditingChanged];
    }
    [self pressSendFrom:v];
    [_wv evaluateJavaScript:@"(function(){var f=document.getElementById('numberInput');if(f){f.value='';f.dispatchEvent(new Event('input',{bubbles:true}));}})();" completionHandler:nil];
    dispatch_async(dispatch_get_main_queue(), ^{ self->_sending = NO; });   // يتجاهل فقط إشعارات المسح الفورية
}

- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m {
    if (![m.body isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *b = m.body;
    if ([b[@"type"] isEqualToString:@"state"]) {   // مزامنة إعدادات الصفحة (عدد الخانات + التفعيل)
        _length = [b[@"length"] integerValue];
        _enabled = [b[@"enabled"] boolValue];
        return;
    }
    NSString *value = b[@"value"];   // رقم اكتمل داخل خانة الصفحة نفسها أو زر «إرسال الآن»
    if (!value.length || !self.active) return;
    UIView *v = _lastInput;
    if (!v || !v.window) v = [self findGameInput];
    if (!v) { [self pageToast:@"لم أجد خانة دردشة اللعبة — افتح الدردشة في الغرفة أولاً"]; return; }
    [self deliver:value to:v];
    [self pageToast:@"تم الإرسال إلى دردشة اللعبة"];
}

- (void)pageToast:(NSString *)msg {   // يستعمل دالة showToast الموجودة في الصفحة نفسها
    [_wv evaluateJavaScript:[NSString stringWithFormat:@"if(typeof showToast==='function')showToast(%@);", DSAwjoodJSString(msg)] completionHandler:nil];
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
#pragma clang diagnostic ignored "-Wundeclared-selector"
- (UIView *)findGameInput {
    SEL tvSel = NSSelectorFromString(@"inputTV");
    for (UIScene *sc in [UIApplication sharedApplication].connectedScenes) {
        if (![sc isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if ([NSStringFromClass(w.class) hasPrefix:@"DS"]) continue;
            UIView *iv = DSAwjoodFindRoomInput(w, 0);
            if (iv && [iv respondsToSelector:tvSel]) {
                id tv = [iv performSelector:tvSel];
                if ([tv isKindOfClass:[UIView class]]) return tv;
            }
        }
    }
    return nil;
}

- (void)pressSendFrom:(UIView *)input {
    SEL clicked = NSSelectorFromString(@"sendButtonClicked:"), sendBtn = NSSelectorFromString(@"sendButton");
    for (UIView *a = input; a; a = a.superview) {   // دردشة الغرف: YLRoomInputView
        if ([NSStringFromClass(a.class) containsString:@"YLRoomInputView"] && [a respondsToSelector:clicked]) {
            id btn = [a respondsToSelector:sendBtn] ? [a performSelector:sendBtn] : nil;
            [a performSelector:clicked withObject:btn];
            return;
        }
    }
    UIView *scope = input.superview;   // دردشة أخرى: زر إرسال قريب من الخانة
    for (int i = 0; i < 4 && scope; i++, scope = scope.superview) {
        UIButton *b = DSAwjoodFindSendButton(scope, 0);
        if (b) { [b sendActionsForControlEvents:UIControlEventTouchUpInside]; return; }
    }
    if ([input isKindOfClass:[UITextField class]]) {   // وإلا Return
        UITextField *tf = (UITextField *)input;
        if ([tf.delegate respondsToSelector:@selector(textFieldShouldReturn:)]) [tf.delegate textFieldShouldReturn:tf];
        else [tf sendActionsForControlEvents:UIControlEventEditingDidEndOnExit];
    } else if ([input isKindOfClass:[UITextView class]]) {
        UITextView *tv = (UITextView *)input;
        if ([tv.delegate respondsToSelector:@selector(textView:shouldChangeTextInRange:replacementText:)])
            [tv.delegate textView:tv shouldChangeTextInRange:NSMakeRange(tv.text.length, 0) replacementText:@"\n"];
    }
}
#pragma clang diagnostic pop
@end

// ===== الأداة العائمة (صغيرة، تُسحب من الشريط العلوي، والصفحة نفسها بدون تعديل مُصغَّرة داخلها) =====
@interface DSAwjoodWindow : UIWindow
@end
@implementation DSAwjoodWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {   // اللمس خارج اللوحة يمرّ للعبة
    UIView *v = [super hitTest:p withEvent:e];
    return (v == self.rootViewController.view || v == self) ? nil : v;
}
@end

@interface DSAwjoodPanelVC : UIViewController
@end
@implementation DSAwjoodPanelVC {
    UIView *_panel;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    const CGFloat k = 0.62, pw = 380, ph = 560, bar = 28;   // الصفحة تُعرض بعرض 380 ثم تُصغَّر 62%
    CGFloat W = pw * k, H = ph * k;
    CGSize sb = UIScreen.mainScreen.bounds.size;
    _panel = [[UIView alloc] initWithFrame:CGRectMake(MAX(4, sb.width - W - 12), 90, W, H + bar)];
    _panel.backgroundColor = DSHex(kBG);
    _panel.layer.cornerRadius = 12; _panel.clipsToBounds = YES;
    _panel.layer.borderWidth = 1.2; _panel.layer.borderColor = [DSHex(kBlue) colorWithAlphaComponent:0.9].CGColor;
    [self.view addSubview:_panel];

    UIView *top = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, bar)];
    top.backgroundColor = DSHex(kNavy);
    [_panel addSubview:top];
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(10, 0, W - 50, bar)];
    title.text = @"الاوجود";
    title.textColor = UIColor.whiteColor; title.font = [UIFont boldSystemFontOfSize:13];
    title.textAlignment = NSTextAlignmentRight;
    [top addSubview:title];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.frame = CGRectMake(0, 0, 40, bar);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    close.tintColor = UIColor.whiteColor;
    [close addTarget:self action:@selector(closeTap) forControlEvents:UIControlEventTouchUpInside];
    [top addSubview:close];
    [top addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)]];

    WKWebView *wv = [[DSAwjood shared] webView];
    [wv removeFromSuperview];
    wv.translatesAutoresizingMaskIntoConstraints = YES;
    wv.layer.anchorPoint = CGPointMake(0, 0);
    wv.bounds = CGRectMake(0, 0, pw, ph);
    wv.layer.position = CGPointMake(0, bar);
    wv.transform = CGAffineTransformMakeScale(k, k);
    wv.alpha = 1; wv.userInteractionEnabled = YES;
    [_panel addSubview:wv];
}
- (void)closeTap { DSAwjoodFloatHide(); }
- (void)drag:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.view];
    CGRect f = _panel.frame, sb = self.view.bounds;
    f.origin.x = MAX(4, MIN(sb.size.width - f.size.width - 4, f.origin.x + t.x));
    f.origin.y = MAX(40, MIN(sb.size.height - f.size.height - 4, f.origin.y + t.y));
    _panel.frame = f; [g setTranslation:CGPointZero inView:self.view];
}
@end

static DSAwjoodWindow *gAwjoodWin;

static BOOL DSAwjoodFloatIsOn(void) { return gAwjoodWin != nil && !gAwjoodWin.hidden; }

static void DSAwjoodFloatShow(void) {
    if (DSAwjoodFloatIsOn()) return;
    UIWindowScene *scene = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if ([sc isKindOfClass:UIWindowScene.class] && sc.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)sc; break;
        }
    }
    DSAwjoodWindow *w = scene ? [[DSAwjoodWindow alloc] initWithWindowScene:scene]
                              : [[DSAwjoodWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    w.windowLevel = UIWindowLevelAlert + 150;
    w.backgroundColor = UIColor.clearColor;
    w.rootViewController = [DSAwjoodPanelVC new];
    w.hidden = NO;
    gAwjoodWin = w;
    [DSAwjood shared].active = YES;
}

static void DSAwjoodFloatHide(void) {
    [DSAwjood shared].active = NO;
    [[DSAwjood shared] parkWebView];   // الصفحة تبقى محمّلة لكن الجسر متوقف
    gAwjoodWin.hidden = YES; gAwjoodWin = nil;
}

#pragma mark - نافذة الكرة العائمة (تمرّر اللمس إلا فوق عناصرها)

@interface DSPassWindow : UIWindow
@end
@implementation DSPassWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v = [super hitTest:p withEvent:e];
    return (v == self.rootViewController.view || v == self) ? nil : v;
}
@end

#pragma mark - المنيو (أسود + أزرق غامق)

@interface DSMenuVC : UIViewController <UIGestureRecognizerDelegate>
@end

@implementation DSMenuVC {
    UIControl *_awjoodRow, *_splitRow;
    DSPill *_awjoodPill, *_splitPill;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

// صفّ خيار: أيقونة + عنوان + وصف + حالة ON/OFF
- (UIControl *)rowTitle:(NSString *)t sub:(NSString *)s icon:(NSString *)ic pill:(DSPill *)pill action:(SEL)sel {
    UIControl *row = [UIControl new];
    row.layer.cornerRadius = 14; row.layer.cornerCurve = kCACornerCurveContinuous; row.layer.borderWidth = 1.2;
    [row addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];

    UILabel *tl = [UILabel new];
    tl.text = t; tl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightHeavy]; tl.textColor = DSHex(kText);
    tl.textAlignment = NSTextAlignmentRight;
    UILabel *sl = [UILabel new];
    sl.text = s; sl.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium]; sl.textColor = DSHex(kDim);
    sl.textAlignment = NSTextAlignmentRight; sl.numberOfLines = 2;
    UIStackView *txt = [[UIStackView alloc] initWithArrangedSubviews:@[tl, sl]];
    txt.axis = UILayoutConstraintAxisVertical; txt.spacing = 2;
    [txt setContentHuggingPriority:1 forAxis:UILayoutConstraintAxisHorizontal];

    UIImageView *iv = [[UIImageView alloc] initWithImage:DSIcon(ic, 18)];
    iv.tintColor = DSHex(kBlueLt); iv.contentMode = UIViewContentModeCenter;
    [iv.widthAnchor constraintEqualToConstant:26].active = YES;
    [pill.widthAnchor constraintEqualToConstant:54].active = YES;
    [pill.heightAnchor constraintEqualToConstant:26].active = YES;

    UIStackView *h = [[UIStackView alloc] initWithArrangedSubviews:@[pill, txt, iv]];
    h.axis = UILayoutConstraintAxisHorizontal; h.spacing = 10; h.alignment = UIStackViewAlignmentCenter;
    h.userInteractionEnabled = NO;
    h.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:h];
    [NSLayoutConstraint activateConstraints:@[
        [h.topAnchor constraintEqualToAnchor:row.topAnchor constant:10],
        [h.bottomAnchor constraintEqualToAnchor:row.bottomAnchor constant:-10],
        [h.leadingAnchor constraintEqualToAnchor:row.leadingAnchor constant:12],
        [h.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-12],
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:60]]];
    return row;
}

- (void)styleRow:(UIControl *)r on:(BOOL)on {
    UIColor *c = DSHex(kBlue);
    r.backgroundColor = [c colorWithAlphaComponent:(on ? 0.20 : 0.07)];
    r.layer.borderColor = [c colorWithAlphaComponent:(on ? 0.95 : 0.35)].CGColor;
    r.layer.shadowColor = c.CGColor; r.layer.shadowRadius = 8; r.layer.shadowOffset = CGSizeZero;
    r.layer.shadowOpacity = on ? 0.55 : 0;
}

- (void)refresh {
    BOOL a = DSAwjoodFloatIsOn(), s = gKbSplit;
    DSPillSet(_awjoodPill, a); DSPillSet(_splitPill, s);
    [self styleRow:_awjoodRow on:a]; [self styleRow:_splitRow on:s];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.66];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeTap)];
    tap.delegate = self;   // الضغط خارج البطاقة فقط يغلق المنيو
    [self.view addGestureRecognizer:tap];

    // ----- البطاقة -----
    DSGradView *card = [DSGradView new];
    CAGradientLayer *gl = (CAGradientLayer *)card.layer;
    gl.colors = @[(id)DSHex(kNavy).CGColor, (id)DSHex(kBG2).CGColor, (id)DSHex(kBG).CGColor];
    gl.startPoint = CGPointMake(0, 0); gl.endPoint = CGPointMake(1, 1);
    card.layer.cornerRadius = 22; card.layer.cornerCurve = kCACornerCurveContinuous;
    card.layer.borderWidth = 1.2; card.layer.borderColor = [DSHex(kBlue) colorWithAlphaComponent:0.75].CGColor;
    DSGlow(card.layer, DSHex(kBlue), 16); card.layer.shadowOpacity = 0.45;
    card.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:card];
    NSLayoutConstraint *w = [card.widthAnchor constraintEqualToConstant:340];
    w.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [card.centerXAnchor constraintEqualToAnchor:self.view.centerXAnchor],
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [card.widthAnchor constraintLessThanOrEqualToConstant:340], w,
        [card.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.view.leadingAnchor constant:20],
        [card.trailingAnchor constraintLessThanOrEqualToAnchor:self.view.trailingAnchor constant:-20]]];

    // ----- الترويسة -----
    UILabel *title = [UILabel new];
    title.attributedText = [[NSAttributedString alloc] initWithString:@"AFLATOON" attributes:@{
        NSForegroundColorAttributeName: UIColor.whiteColor, NSFontAttributeName: DSMono(21, UIFontWeightHeavy),
        NSKernAttributeName: @(3.0) }];
    title.textAlignment = NSTextAlignmentCenter; DSGlow(title.layer, DSHex(kBlue), 8);
    UILabel *sub = [UILabel new];
    sub.text = @"الاوجود  •  تفكيك الحروف"; sub.textAlignment = NSTextAlignmentCenter;
    sub.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; sub.textColor = DSHex(kBlueLt);
    UIStackView *head = [[UIStackView alloc] initWithArrangedSubviews:@[title, sub]];
    head.axis = UILayoutConstraintAxisVertical; head.spacing = 3;

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    [close setTitle:@"✕" forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    close.tintColor = DSHex(kDim);
    [close addTarget:self action:@selector(closeTap) forControlEvents:UIControlEventTouchUpInside];
    close.translatesAutoresizingMaskIntoConstraints = NO;

    // ----- الخيارات -----
    _awjoodPill = [DSPill new]; _splitPill = [DSPill new];
    _awjoodRow = [self rowTitle:@"الاوجود" sub:@"أداة عائمة: إرسال تلقائي للأرقام في دردشة اللعبة"
                           icon:@"bolt.fill" pill:_awjoodPill action:@selector(awjoodTap)];
    _splitRow = [self rowTitle:@"تفكيك الحروف" sub:@"حسين ← ح س ي ن (على أي حقل كتابة)"
                          icon:@"textformat" pill:_splitPill action:@selector(splitTap)];

    // ----- الحقوق -----
    UIView *line = [UIView new]; line.backgroundColor = [DSHex(kLine) colorWithAlphaComponent:0.9];
    [line.heightAnchor constraintEqualToConstant:1].active = YES;
    UILabel *credit = [UILabel new];
    credit.text = @"© حقوق أفلاطون وكردي"; credit.textAlignment = NSTextAlignmentCenter;
    credit.font = [UIFont systemFontOfSize:14 weight:UIFontWeightHeavy]; credit.textColor = DSHex(kBlueLt);
    DSGlow(credit.layer, DSHex(kBlue), 5);
    UILabel *credit2 = [UILabel new];
    credit2.text = @"AFLATOON  •  جميع الحقوق محفوظة"; credit2.textAlignment = NSTextAlignmentCenter;
    credit2.font = DSMono(10, UIFontWeightSemibold); credit2.textColor = DSHex(kDim);
    UIStackView *foot = [[UIStackView alloc] initWithArrangedSubviews:@[credit, credit2]];
    foot.axis = UILayoutConstraintAxisVertical; foot.spacing = 3;

    UIStackView *st = [[UIStackView alloc] initWithArrangedSubviews:@[head, _awjoodRow, _splitRow, line, foot]];
    st.axis = UILayoutConstraintAxisVertical; st.spacing = 12;
    [st setCustomSpacing:16 afterView:head];
    [st setCustomSpacing:16 afterView:_splitRow];
    st.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:st];
    [card addSubview:close];
    [NSLayoutConstraint activateConstraints:@[
        [st.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [st.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
        [st.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [st.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [close.topAnchor constraintEqualToAnchor:card.topAnchor constant:6],
        [close.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:6],
        [close.widthAnchor constraintEqualToConstant:36], [close.heightAnchor constraintEqualToConstant:36]]];
    [self refresh];
}

- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self refresh]; }

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldReceiveTouch:(UITouch *)t { return t.view == self.view; }

- (void)closeTap { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)awjoodTap {   // يظهر/يخفي الأداة العائمة
    if (DSAwjoodFloatIsOn()) DSAwjoodFloatHide(); else DSAwjoodFloatShow();
    [self refresh];
}

- (void)splitTap {    // تفكيك الحروف
    gKbSplit = !gKbSplit;
    [NSUserDefaults.standardUserDefaults setBool:gKbSplit forKey:AKSplitKey];
    [self refresh];
}
@end

#pragma mark - الكرة العائمة

@interface DSRootVC : UIViewController
@end
@implementation DSRootVC {
    UIButton *_fab; UIView *_ring; UILabel *_banner;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    _ring = [[UIView alloc] initWithFrame:CGRectMake(16, 140, 56, 56)];
    _ring.layer.cornerRadius = 28; _ring.layer.borderWidth = 1.5; _ring.layer.borderColor = DSHex(kBlue).CGColor;
    _ring.userInteractionEnabled = NO; [self.view addSubview:_ring];
    _fab = [UIButton buttonWithType:UIButtonTypeCustom];
    _fab.frame = CGRectMake(16, 140, 56, 56);
    _fab.backgroundColor = [DSHex(kBG) colorWithAlphaComponent:0.94];
    _fab.layer.cornerRadius = 28; _fab.layer.borderWidth = 1.5; _fab.layer.borderColor = DSHex(kBlue).CGColor;
    DSGlow(_fab.layer, DSHex(kBlue), 10);
    [_fab setImage:DSIcon(@"dot.radiowaves.left.and.right", 22) forState:UIControlStateNormal]; _fab.tintColor = DSHex(kBlueLt);
    [_fab addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    [_fab addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [self.view addSubview:_fab];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(startPulse) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)startPulse {
    [_ring.layer removeAllAnimations];
    CABasicAnimation *s = [CABasicAnimation animationWithKeyPath:@"transform.scale"]; s.fromValue = @1; s.toValue = @1.7;
    CABasicAnimation *o = [CABasicAnimation animationWithKeyPath:@"opacity"]; o.fromValue = @0.7; o.toValue = @0;
    CAAnimationGroup *g = [CAAnimationGroup animation]; g.animations = @[s, o]; g.duration = 1.8; g.repeatCount = HUGE_VALF;
    [_ring.layer addAnimation:g forKey:@"pulse"];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self startPulse];
    if (_banner) return;
    _banner = [UILabel new]; _banner.text = @"  ◉ AFLATOON  •  © حقوق أفلاطون وكردي  ";
    _banner.font = DSMono(11, UIFontWeightBold); _banner.textColor = DSHex(kBlueLt);
    _banner.backgroundColor = [DSHex(kBG) colorWithAlphaComponent:0.95];
    _banner.layer.cornerRadius = 12; _banner.layer.borderWidth = 1; _banner.layer.borderColor = DSHex(kBlue).CGColor; _banner.clipsToBounds = YES;
    [_banner sizeToFit];
    CGFloat bw = _banner.bounds.size.width + 8, bh = 26;
    _banner.frame = CGRectMake((self.view.bounds.size.width - bw) / 2, self.view.safeAreaInsets.top + 6, bw, bh);
    _banner.textAlignment = NSTextAlignmentCenter; _banner.alpha = 0;
    [self.view addSubview:_banner];
    [UIView animateWithDuration:0.35 animations:^{ self->_banner.alpha = 1; } completion:^(BOOL f) {
        [UIView animateWithDuration:0.6 delay:3.0 options:0 animations:^{ self->_banner.alpha = 0; } completion:nil];
    }];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect b = self.view.bounds; CGPoint c = _fab.center;
    c.x = MIN(MAX(c.x, 28), b.size.width - 28); c.y = MIN(MAX(c.y, 28), b.size.height - 28);
    _fab.center = c; _ring.center = c;
}
- (void)pan:(UIPanGestureRecognizer *)g {
    CGPoint t = [g translationInView:self.view];
    _fab.center = CGPointMake(_fab.center.x + t.x, _fab.center.y + t.y); _ring.center = _fab.center;
    [g setTranslation:CGPointZero inView:self.view];
    [self.view setNeedsLayout];
}
- (void)open {
    if (self.presentedViewController) return;
    DSMenuVC *vc = [DSMenuVC new];
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:vc animated:YES completion:nil];
}
@end

static DSPassWindow *gWindow;

static void DSShow(void) {
    if (gWindow) return;
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if ([s isKindOfClass:UIWindowScene.class] && s.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)s; break;
        }
    }
    DSPassWindow *w = scene ? [[DSPassWindow alloc] initWithWindowScene:scene]
                            : [[DSPassWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    w.windowLevel = UIWindowLevelAlert + 100;
    w.backgroundColor = UIColor.clearColor;
    w.rootViewController = [DSRootVC new];
    w.hidden = NO;
    gWindow = w;
}

__attribute__((constructor)) static void DSInit(void) {
    @autoreleasepool {
        gKbSplit = [NSUserDefaults.standardUserDefaults boolForKey:AKSplitKey];
        %init(DSKeyboardHooks);   // الكيبورد: تفكيك الحروف
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ DSShow(); });
        }];
    }
}

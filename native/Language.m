#import "Snips.h"

static BOOL chinese;
BOOL useChinese(NSInteger language, NSString *primary) {
    if (language == 1)
        return NO;
    if (language == 2)
        return YES;
    return [[NSLocale localeWithLocaleIdentifier:primary].languageCode isEqualToString:@"zh"];
}
void loadLanguage(void) {
    chinese =
        useChinese([prefs() integerForKey:@"language"], NSLocale.preferredLanguages.firstObject ?: @"en");
}
NSString *L(NSString *en, NSString *zh) { return chinese ? zh : en; }

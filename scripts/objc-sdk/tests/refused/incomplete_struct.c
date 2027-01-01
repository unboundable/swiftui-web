// on WebAssembly a cast of objc_msgSend needs the definition of struct Rect; that of a template counts from its first use, as in sizeof
#include <objc/message.h>

struct Rect;
typedef void (*SetRect)(id, SEL, struct Rect);
SetRect setter(void);
SetRect setter(void) { return (SetRect)objc_msgSend; }

// on WebAssembly a cast of objc_msgSend needs the definition of each struct in the type of the method
#include <objc/message.h>

struct Rect;
typedef void (*SetRect)(id, SEL, struct Rect);
SetRect setter(void);
SetRect setter(void) { return (SetRect)objc_msgSend; }

#include "qmltypes.h"

#include "highlighter.h"
#include "terminal.h"

#include <qqml.h>

void registerQmlTypes() {
    qmlRegisterType<Highlighter>("Taller", 1, 0, "Highlighter");
    qmlRegisterType<TerminalSession>("Taller", 1, 0, "TerminalSession");
}

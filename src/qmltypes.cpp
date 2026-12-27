#include "qmltypes.h"

#include "highlighter.h"

#include <qqml.h>

void registerQmlTypes() {
    qmlRegisterType<Highlighter>("Taller", 1, 0, "Highlighter");
}

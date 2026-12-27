#include "qml_dev.h"

#include <QtCore/QFileInfo>
#include <QtCore/QTimer>
#include <QtCore/QUrl>
#include <QtGui/QGuiApplication>
#include <QtGui/QWindow>
#include <QtGui/qpa/qwindowsysteminterface_p.h>
#include <QtQml/QQmlAbstractUrlInterceptor>
#include <QtQml/QQmlDebuggingEnabler>

#include <array>
#include <utility>

void hyperbox_app_enable_qml_debugging()
{
    QQmlDebuggingEnabler::enableDebugging(true);
}

namespace {

// A QML module in the compiled resources, and the crate folder it was built from: cxx-qt keeps
// each file's path relative to the crate (`qrc:/qt/qml/Hyperbox/Ui/qml/controls/Button.qml` is
// `crates/ui/qml/controls/Button.qml`).
struct Module
{
    QString resourcePrefix;
    QString dir;
};

// Resource QML and JavaScript files go to their source file. A relative URL in a source file
// (`shaders/boxshadow.frag.qsb`, `../images/hyperbox-icon.png`) that names no source file goes
// back to the resources, where the build put it.
class SourceInterceptor final : public QQmlAbstractUrlInterceptor
{
public:
    explicit SourceInterceptor(std::array<Module, 2> modules) : m_modules(std::move(modules)) { }

    QUrl intercept(const QUrl &url, DataType type) override
    {
        if (url.scheme() == QLatin1String("qrc")) {
            if (type != QmlFile && type != JavaScriptFile)
                return url;
            const QString path = url.path();
            for (const Module &module : m_modules) {
                if (!path.startsWith(module.resourcePrefix))
                    continue;
                const QString file = module.dir + path.mid(module.resourcePrefix.size());
                return QFileInfo::exists(file) ? QUrl::fromLocalFile(file) : url;
            }
        } else if (url.isLocalFile() && type != QmldirFile) {
            // A directory import (`import "support"` in a test) asks for a qmldir that need not
            // exist; it is no resource either.
            const QString file = url.toLocalFile();
            for (const Module &module : m_modules) {
                if (!file.startsWith(module.dir) || QFileInfo::exists(file))
                    continue;
                QUrl resource;
                resource.setScheme(QStringLiteral("qrc"));
                resource.setPath(module.resourcePrefix + file.mid(module.dir.size()));
                return resource;
            }
        }
        return url;
    }

private:
    std::array<Module, 2> m_modules;
};

} // namespace

void hyperbox_app_load_qml_from_source(QQmlApplicationEngine &engine, const QString &appDir,
                                      const QString &uiDir)
{
    // `Hyperbox.Ui` first: its prefix is inside the prefix of `Hyperbox`.
    auto *interceptor = new SourceInterceptor({
            Module { QStringLiteral("/qt/qml/Hyperbox/Ui/"), uiDir + QLatin1Char('/') },
            Module { QStringLiteral("/qt/qml/Hyperbox/"), appDir + QLatin1Char('/') },
    });
    engine.addUrlInterceptor(interceptor);
    // The engine does not own interceptors; this one lives as long as the engine.
    QObject::connect(&engine, &QObject::destroyed, [interceptor] { delete interceptor; });
}

namespace {

// Drops what the desktop does to a window that still shows: "no window has the focus" (another app
// took it) and "not exposed" (another window covers it, and Qt would stop to lay out and draw).
class WindowKeeper final : public QWindowSystemEventHandler
{
public:
    bool sendEvent(QWindowSystemInterfacePrivate::WindowSystemEvent *event) override
    {
        if (event->type == QWindowSystemInterfacePrivate::FocusWindow) {
            const QWindow *now = QGuiApplication::focusWindow();
            if (!static_cast<QWindowSystemInterfacePrivate::FocusWindowEvent *>(event)->focused && now
                && now->isVisible())
                return true;
        }
        if (event->type == QWindowSystemInterfacePrivate::Expose) {
            const auto *expose = static_cast<QWindowSystemInterfacePrivate::ExposeEvent *>(event);
            if (!expose->isExposed && expose->window && expose->window->isVisible())
                return true;
        }
        return QWindowSystemEventHandler::sendEvent(event);
    }
};

} // namespace

void hyperbox_app_keep_windows_active()
{
    static WindowKeeper keeper;
    QWindowSystemInterfacePrivate::installWindowSystemEventHandler(&keeper);
    // The desktop may never give the first window the focus, or the next one after a window goes.
    auto *timer = new QTimer(qGuiApp);
    QObject::connect(timer, &QTimer::timeout, timer, [] {
        if (QGuiApplication::focusWindow())
            return;
        for (QWindow *window : QGuiApplication::topLevelWindows()) {
            if (window->isVisible())
                return QWindowSystemInterface::handleFocusWindowChanged(window);
        }
    });
    timer->start(10);
}

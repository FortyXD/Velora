#include <QCursor>
#include <QGuiApplication>
#include <QPainter>
#include <QPainterPath>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QQmlExtensionPlugin>
#include <QtMath>

class DesktopDragCursor : public QObject {
    Q_OBJECT
    qint64 cursorKey = 0;

public:
    ~DesktopDragCursor() override { release(); }

    Q_INVOKABLE bool begin(QQuickItem *card, QObject *result, QSizeF logicalSize, QPointF hotspot) {
        release();
        const auto *grab = qobject_cast<QQuickItemGrabResult *>(result);
        if (!card || !card->window() || !grab || grab->image().isNull() || logicalSize.isEmpty()
            || !qIsFinite(logicalSize.width()) || !qIsFinite(logicalSize.height())
            || !qIsFinite(hotspot.x()) || !qIsFinite(hotspot.y())
            || !QGuiApplication::platformName().startsWith(QStringLiteral("wayland")))
            return false;
        // Wayland cursor buffer scales are integers. The compositor maps the logical hotspot
        // onto a fractional-scale output, including when a small or large widget is held.
        const int dpr = qMax(1, qCeil(card->window()->effectiveDevicePixelRatio()));
        constexpr int pointerMargin = 18;
        if (qMax(logicalSize.width(), logicalSize.height()) + pointerMargin > 2048. / dpr)
            return false;
        const QSize pixels(qCeil(logicalSize.width() + pointerMargin) * dpr,
                           qCeil(logicalSize.height() + pointerMargin) * dpr);
        QImage image(pixels, QImage::Format_ARGB32_Premultiplied);
        if (image.isNull())
            return false;
        image.fill(Qt::transparent);
        image.setDevicePixelRatio(dpr);
        QPainter painter(&image);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        const QImage frame = grab->image();
        painter.drawImage(QRectF(QPointF(), logicalSize), frame, QRectF(frame.rect()));
        painter.translate(hotspot);
        painter.setRenderHint(QPainter::Antialiasing);
        QPainterPath arrow;
        arrow.moveTo(0, 0);
        arrow.lineTo(1, 15);
        arrow.lineTo(5, 11);
        arrow.lineTo(8, 17);
        arrow.lineTo(11, 15);
        arrow.lineTo(8, 10);
        arrow.lineTo(15, 10);
        arrow.closeSubpath();
        painter.setPen(QPen(Qt::white, 1.5, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin));
        painter.setBrush(Qt::black);
        painter.drawPath(arrow);
        painter.end();

        const QCursor cursor(QPixmap::fromImage(image), qRound(hotspot.x()), qRound(hotspot.y()));
        cursorKey = cursor.pixmap().cacheKey();
        if (!cursorKey)
            return false;
        // Qt Quick keeps its own override while a MouseArea owns the button. Put the sprite
        // above that override for exactly this Quickshell grab. Other clients own their cursors.
        QGuiApplication::setOverrideCursor(cursor);
        return true;
    }

    Q_INVOKABLE void release() {
        if (!cursorKey || !QGuiApplication::instance() || QGuiApplication::closingDown())
            return;
        QList<QCursor> above;
        while (const auto *top = QGuiApplication::overrideCursor()) {
            const bool ours = top->shape() == Qt::BitmapCursor && top->pixmap().cacheKey() == cursorKey;
            if (!ours)
                above.append(*top);
            QGuiApplication::restoreOverrideCursor();
            if (ours)
                break;
        }
        for (auto it = above.crbegin(); it != above.crend(); ++it)
            QGuiApplication::setOverrideCursor(*it);
        cursorKey = 0;
    }
};

class WidgetCursorPlugin final : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override { qmlRegisterType<DesktopDragCursor>(uri, 1, 0, "DesktopDragCursor"); }
};

#include "widgetcursor.moc"

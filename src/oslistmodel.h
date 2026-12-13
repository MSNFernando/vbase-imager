/*
 * SPDX-License-Identifier: Apache-2.0
 * Copyright (C) 2020 Raspberry Pi Ltd
 */

#ifndef OSLISTMODEL_H
#define OSLISTMODEL_H

#include <QAbstractItemModel>
#include <QVariantMap>
#ifndef CLI_ONLY_BUILD
#include <QQmlEngine>
#endif

class ImageWriter;

/*
  Implements a model for OSPopup.qml

  The model is flat since it moved from QML to C++, the current GUI is expecting a list model
  not a tree model. The next step for improvement would be turning this into a tree model instead of storing
  JSON in 'subitemsJson', + a QSortFilterProxyModel so we can change root index easily.
*/
class OSListModel : public QAbstractListModel
{
    Q_OBJECT
#ifndef CLI_ONLY_BUILD
    QML_ELEMENT
    QML_UNCREATABLE("Created by C++")
#endif
public:

    enum OSListRole {
        NameRole = Qt::UserRole + 1,
        DescriptionRole,
        DevicesRole,
        CapabilitiesRole,
        ExtractSha256Role,
        BmapUrlRole,
        ExtractSizeRole,
        IconRole,
        ImageDownloadSizeRole,
        InitFormatRole,
        ReleaseDataRole,
        UrlRole,
        RandomRole,
        SubItemsJsonRole,
        TooltipRole,
        WebsiteRole,
        ArchitectureRole,
        PiConnectRole,
        EulaUrlRole,
        MinDriveSizeRole,
        ProductRole,
    };

    struct OS {
        QString name;
        QString description;
        QStringList devices; // not used by QML but present in JSON
        QStringList capabilities;
        QString icon;
        QString initFormat;
        QString releaseDate;
        QString url;
        QString subitemsJson;
        QString subitemsUrl;
        QString tooltip;
        QString website;
        QString extractSha256;
        QString bmapUrl;       // Optional bmap file URL for fastboot DONT_CARE optimisation
        QString architecture; // Architecture this OS expects (armel, armhf, armv8)
        QString eulaUrl;      // Optional licence the user must accept before writing

        quint64 imageDownloadSize = 0;
        quint64 extractSize = 0;
        // vBase Imager: smallest stick this release may go on (bytes); 0 = the default
        // (a vBase server's 32 GB stick). thinOS needs far less.
        quint64 minDriveSize = 0;
        // vBase Imager: which product's tab the entry belongs to ("vbase", "thinos"…);
        // empty is vBase
        QString product;

        bool random = false;
        bool enableRPiConnect = false;
    };

    explicit OSListModel(ImageWriter &);

    // vBase Imager: the release list has a tab per product (vBase, thinOS…). The model shows
    // the entries of one product; products lists them all, in the order the list first names
    // them. Entries without "product" are vBase's.
    Q_PROPERTY(QString productFilter READ productFilter WRITE setProductFilter NOTIFY productFilterChanged)
    Q_PROPERTY(QStringList products READ products NOTIFY productsChanged)
    QString productFilter() const { return _productFilter; }
    void setProductFilter(const QString &product);
    QStringList products() const { return _products; }
    static QString productOf(const OS &os) { return os.product.isEmpty() ? QStringLiteral("vbase") : os.product; }

    Q_INVOKABLE bool reload();

    // One row as a map keyed by role name.
    //
    // QML cannot read a C++ model's rows on its own: roleNames() is a plain
    // virtual, not invokable, so a view that asks for it gets nothing. The
    // list views need those rows whenever the delegate is unavailable --
    // the current item scrolled out of view and recycled, or a search for a
    // row that was never realised -- and without this they were handed an
    // empty object and treated it as an entry with no url.
    Q_INVOKABLE QVariantMap get(int row) const;
    // Emit dataChanged for all rows without resetting the model
    Q_INVOKABLE void softRefresh();

    // Adds "(Recommended)" to the description of the first OS
    Q_INVOKABLE void markFirstAsRecommended();

    // The same, on rows that are not in the model yet.
    static void markRecommendedIn(QVector<OS> &rows);

    // Replace the rows with `next`, reporting the difference rather than a
    // reset.
    //
    // A reset destroys every delegate in the view, which costs more than the
    // rebuilding: it drops the scroll position and the highlight, and it
    // loses whatever click was in progress. Qt delivers a click only when
    // the press and the release reach the same item, so a list rebuilt
    // between the two swallows it -- the user presses, the list refills,
    // nothing is selected, and they click a second time. That is reachable:
    void applyRows(QVector<OS> &&next);

signals:
    void eventOsListParse(quint32 durationMs, bool success);
    void productFilterChanged();
    void productsChanged();

public slots:

protected:
    int rowCount(const QModelIndex &) const override;
    QHash<int, QByteArray> roleNames() const override;
    QVariant data(const QModelIndex &index, int role) const override;

private:
    // The rows of the product shown, reported to the view as a difference (see applyRows)
    void applyVisibleRows(QVector<OS> &&next);
    QVector<OS> _allRows;
    QString _productFilter;
    QStringList _products;
    QVector<OS> _osList;
    ImageWriter &_imageWriter;
};

#endif

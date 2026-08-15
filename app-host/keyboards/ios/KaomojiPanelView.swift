//
//  KaomojiPanelView.swift
//  AuraKeyboard
//
//  The kaomoji picker: one horizontally-swipeable row per feeling, stacked
//  vertically so several groups are on screen at once.
//
//  WHY THIS SHAPE. A grid of every face at once is unreadable — kaomoji are
//  wildly different widths, from "(-_-)" to "(╯°□°）╯︵ ┻━┻", so a fixed grid
//  either clips the long ones or wastes half the row on the short ones. One
//  self-sizing chip per face, in a row that scrolls sideways, lets each face
//  take exactly the width it needs. Groups then stack vertically, so the
//  feeling you want is a glance away and the choices within it are a swipe.
//
//  MEMORY. Text only — no images, no attributed strings. The collection view
//  reuses a handful of cells regardless of catalogue size, which matters in a
//  keyboard extension where going past ~60MB gets the process killed and the
//  user silently dropped back to the previous keyboard.
//

#if canImport(UIKit)
import UIKit

protocol KaomojiPanelViewDelegate: AnyObject {
    func kaomojiPanel(_ panel: KaomojiPanelView, didPick kaomoji: String)
    func kaomojiPanelDidTapBackspace(_ panel: KaomojiPanelView)
    func kaomojiPanelDidTapClose(_ panel: KaomojiPanelView)
}

final class KaomojiPanelView: UIView {

    weak var delegate: KaomojiPanelViewDelegate?

    private var theme: KeyboardTheme
    private var collectionView: UICollectionView!
    private let footer = UIView()
    private let closeButton = UIButton(type: .system)
    private let backspaceButton = UIButton(type: .system)

    /// Height of the bar along the bottom holding "ABC" and backspace. Matches
    /// the keyboard's own bottom row closely enough to read as part of it.
    private static let footerHeight: CGFloat = 44

    init(theme: KeyboardTheme) {
        self.theme = theme
        super.init(frame: .zero)
        buildCollectionView()
        buildFooter()
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Building

    private func buildCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] _, _ in
            self?.groupSection() ?? KaomojiPanelView.fallbackSection()
        }
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.register(Cell.self, forCellWithReuseIdentifier: Cell.reuseID)
        collectionView.register(Header.self,
                                forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader,
                                withReuseIdentifier: Header.reuseID)
        addSubview(collectionView)
    }

    /// One group: a single row of self-sizing chips that scrolls sideways,
    /// under a small caption naming the feeling.
    private func groupSection() -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .estimated(76), heightDimension: .absolute(38)))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .estimated(76),
                                               heightDimension: .absolute(38)),
            subitems: [item])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = 6
        section.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 8, bottom: 10, trailing: 8)
        section.boundarySupplementaryItems = [
            NSCollectionLayoutBoundarySupplementaryItem(
                layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                                   heightDimension: .absolute(18)),
                elementKind: UICollectionView.elementKindSectionHeader,
                alignment: .top)
        ]
        return section
    }

    private static func fallbackSection() -> NSCollectionLayoutSection {
        let item = NSCollectionLayoutItem(layoutSize: NSCollectionLayoutSize(
            widthDimension: .fractionalWidth(1), heightDimension: .absolute(38)))
        return NSCollectionLayoutSection(group: .horizontal(
            layoutSize: NSCollectionLayoutSize(widthDimension: .fractionalWidth(1),
                                               heightDimension: .absolute(38)),
            subitems: [item]))
    }

    private func buildFooter() {
        addSubview(footer)

        closeButton.setTitle("ABC", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        closeButton.accessibilityLabel = "Back to letters"
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        footer.addSubview(closeButton)

        backspaceButton.setImage(UIImage(systemName: "delete.left"), for: .normal)
        backspaceButton.accessibilityLabel = "Delete"
        backspaceButton.addTarget(self, action: #selector(backspaceTapped), for: .touchUpInside)
        footer.addSubview(backspaceButton)
    }

    // MARK: Theme + layout

    func applyTheme(_ theme: KeyboardTheme) {
        self.theme = theme
        backgroundColor = KeyboardView.resolvedChromeBackground(theme)
        footer.backgroundColor = .clear
        closeButton.setTitleColor(theme.primaryKeyForeground, for: .normal)
        backspaceButton.tintColor = theme.primaryKeyForeground
        collectionView.reloadData()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let footerY = bounds.height - Self.footerHeight - safeAreaInsets.bottom
        collectionView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, footerY))
        footer.frame = CGRect(x: 0, y: footerY, width: bounds.width, height: Self.footerHeight)
        closeButton.frame = CGRect(x: 8, y: 0, width: 64, height: Self.footerHeight)
        backspaceButton.frame = CGRect(x: bounds.width - 72, y: 0, width: 64, height: Self.footerHeight)
    }

    @objc private func closeTapped() { delegate?.kaomojiPanelDidTapClose(self) }
    @objc private func backspaceTapped() { delegate?.kaomojiPanelDidTapBackspace(self) }

    // MARK: Cells

    final class Cell: UICollectionViewCell {
        static let reuseID = "kaomoji"
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
            label.font = .systemFont(ofSize: 16)
            contentView.addSubview(label)
            contentView.layer.cornerCurve = .continuous
            contentView.layer.cornerRadius = 8
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            label.frame = contentView.bounds.insetBy(dx: 8, dy: 4)
        }

        override var isHighlighted: Bool {
            didSet { contentView.alpha = isHighlighted ? 0.5 : 1.0 }
        }
    }

    final class Header: UICollectionReusableView {
        static let reuseID = "kaomoji-header"
        let label = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            addSubview(label)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            label.frame = bounds.insetBy(dx: 12, dy: 0)
        }
    }
}

// MARK: - Data

extension KaomojiPanelView: UICollectionViewDataSource, UICollectionViewDelegate {

    func numberOfSections(in collectionView: UICollectionView) -> Int {
        KaomojiCatalog.groups.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        numberOfItemsInSection section: Int) -> Int {
        KaomojiCatalog.groups[section].entries.count
    }

    func collectionView(_ collectionView: UICollectionView,
                        cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: Cell.reuseID, for: indexPath) as! Cell
        let text = KaomojiCatalog.groups[indexPath.section].entries[indexPath.item]
        cell.label.text = text
        cell.label.textColor = theme.primaryKeyForeground
        cell.contentView.backgroundColor = theme.primaryKeyBackground
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = text
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        viewForSupplementaryElementOfKind kind: String,
                        at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(
            ofKind: kind, withReuseIdentifier: Header.reuseID, for: indexPath) as! Header
        header.label.text = KaomojiCatalog.groups[indexPath.section].name.uppercased()
        header.label.textColor = theme.primaryKeyForeground.withAlphaComponent(0.55)
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        delegate?.kaomojiPanel(self, didPick:
            KaomojiCatalog.groups[indexPath.section].entries[indexPath.item])
    }
}
#endif

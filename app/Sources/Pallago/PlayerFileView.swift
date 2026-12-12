import AppKit
import PallagoCore
import SwiftUI
import UniformTypeIdentifiers

/// Makes a player settings file ("YAML") for a host: pick a game, choose a name, adjust options, save or share.
struct PlayerFileView: View {
  private let onDone: () -> Void

  init(onDone: @escaping () -> Void) { self.onDone = onDone }

  @State private var catalog = Catalog.live()
  @State private var games: [String]?
  @State private var gamesError: String?
  @State private var search = ""
  @State private var game: String?
  @State private var options: GameOptions?
  @State private var optionsError: String?
  @State private var name = ""
  @State private var values: [String: JSONValue] = [:]
  @State private var showMore = false
  @State private var busy = false
  @State private var problem: String?
  @State private var savedTo: String?
  @State private var shareAnchor = ShareAnchor.Box()
  @Environment(\.colorScheme) private var scheme

  private func c(_ t: Token) -> Color { Theme.color(t, scheme) }

  var body: some View {
    HStack(spacing: 0) {
      gamePicker
      c(.separator).frame(width: 1)
      VStack(spacing: 0) {
        header
        c(.separator).frame(height: 1)
        if let game {
          form(game)
        } else {
          placeholder("Pick your game from the list to start.")
        }
      }
    }
    .task { await loadGames() }
    .task(id: game) { await loadOptions() }
  }

  // MARK: Game list

  private var filteredGames: [String] {
    let all = games ?? []
    let query = search.trimmingCharacters(in: .whitespaces)
    return query.isEmpty ? all : all.filter { $0.localizedStandardContains(query) }
  }

  private var gamePicker: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Your game").font(.rounded(15)).foregroundStyle(c(.text))
        .accessibilityAddTraits(.isHeader)
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(c(.muted)).accessibilityHidden(true)
        TextField("Search games", text: $search)
          .textFieldStyle(.plain)
          .accessibilityLabel("Search games")
      }
      .font(.system(size: 13))
      .padding(.horizontal, 10).padding(.vertical, 6)
      .background(c(.panel), in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))

      if let gamesError {
        Text(gamesError).font(.system(size: 12)).foregroundStyle(c(.hint))
        if catalog != nil {
          Button("Try again") { Task { await loadGames() } }.font(.system(size: 12))
        }
        Spacer()
      } else if games == nil {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("Loading games…").font(.system(size: 12)).foregroundStyle(c(.muted))
        }
        Spacer()
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 1) {
            ForEach(filteredGames, id: \.self) { title in
              gameRow(title)
            }
            if filteredGames.isEmpty {
              Text("No game matches \u{201C}\(search)\u{201D}.").font(.system(size: 12)).foregroundStyle(c(.muted))
                .padding(.vertical, 6)
            }
          }
        }
      }
    }
    .padding(14)
    .frame(width: 250)
    .frame(maxHeight: .infinity, alignment: .top)
  }

  private func gameRow(_ title: String) -> some View {
    let on = title == game
    return Button { choose(title) } label: {
      Text(title)
        .font(.system(size: 13, weight: on ? .semibold : .regular))
        .foregroundStyle(on ? c(.sidebarText) : c(.text))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(on ? c(.sidebarSelection) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
  }

  // MARK: Header and form

  private var header: some View {
    HStack(alignment: .top, spacing: 12) {
      VStack(alignment: .leading, spacing: 3) {
        Text("Make your player file").font(.rounded(19)).foregroundStyle(c(.text))
          .accessibilityAddTraits(.isHeader)
        Text("The host of a game asks each player for one of these. It tells Archipelago which game you're playing and how you'd like it set up.")
          .font(.system(size: 12)).foregroundStyle(c(.muted))
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Button("Done", action: onDone)
        .font(.system(size: 13))
        .keyboardShortcut(.cancelAction)
    }
    .padding(.horizontal, 22).padding(.vertical, 16)
  }

  private func placeholder(_ text: String) -> some View {
    Text(text).font(.system(size: 13)).foregroundStyle(c(.muted))
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  @ViewBuilder
  private func form(_ game: String) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        card {
          VStack(alignment: .leading, spacing: 6) {
            Text("Player name").font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
            TextField("", text: $name, prompt: Text("e.g. Bridge"))
              .textFieldStyle(.plain)
              .font(.system(size: 13)).foregroundStyle(c(.text))
              .accessibilityLabel("Player name")
              .padding(.horizontal, 10).padding(.vertical, 7)
              .background(c(.window), in: RoundedRectangle(cornerRadius: 8))
              .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c(.separator)))
              .frame(maxWidth: 260)
            Text("How you'll appear to the other players, and what you'll type to join. Up to 16 characters, and everyone in the game needs a different name.")
              .font(.system(size: 11)).foregroundStyle(c(.muted))
              .fixedSize(horizontal: false, vertical: true)
            if !name.isEmpty, let issue = playerNameProblem(name) {
              Text(issue).font(.system(size: 11)).foregroundStyle(c(.hint))
            }
          }
        }
        optionsCard(game)
      }
      .padding(22)
      .frame(maxWidth: 640, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    c(.separator).frame(height: 1)
    footer(game)
  }

  @ViewBuilder
  private func optionsCard(_ game: String) -> some View {
    card {
      VStack(alignment: .leading, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Game options").font(.system(size: 13, weight: .semibold)).foregroundStyle(c(.text))
          Text("Everything starts at \(game)'s usual settings. Change only what your group agreed on.")
            .font(.system(size: 11)).foregroundStyle(c(.muted))
            .fixedSize(horizontal: false, vertical: true)
        }
        if let optionsError {
          Text(optionsError).font(.system(size: 12)).foregroundStyle(c(.hint))
        } else if let options, options.game == game {
          let (common, more) = OptionLayout.split(options.groups)
          ForEach(common) { optionRow($0) }
          if !more.isEmpty {
            DisclosureGroup(isExpanded: $showMore) {
              VStack(alignment: .leading, spacing: 10) {
                ForEach(more, id: \.name) { group in
                  Text(group.name.uppercased())
                    .font(.system(size: 11, weight: .medium)).kerning(0.6).foregroundStyle(c(.muted))
                    .padding(.top, 8)
                  ForEach(group.options) { optionRow($0) }
                }
              }
              .padding(.top, 4)
            } label: {
              Text("More options (\(more.reduce(0) { $0 + $1.options.count }))")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(c(.accentText))
            }
          }
        } else {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Loading options…").font(.system(size: 12)).foregroundStyle(c(.muted))
          }
        }
      }
    }
  }

  private func footer(_ game: String) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        if let problem {
          Text(problem).foregroundStyle(c(.hint))
        } else if let savedTo {
          Text("Saved to \((savedTo as NSString).abbreviatingWithTildeInPath). Send it to your host.")
            .foregroundStyle(c(.muted))
        }
      }
      .font(.system(size: 12))
      .lineLimit(2)
      Spacer()
      if busy { ProgressView().controlSize(.small) }
      Button("Share…") { Task { await share(game) } }
        .disabled(!canMake)
        .background(ShareAnchor(box: shareAnchor))
      Button(action: { Task { await save(game) } }) {
        Text("Save…")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(c(.onAccent))
          .padding(.horizontal, 18).padding(.vertical, 6)
          .background(c(scheme == .dark ? .accent : .accentText), in: Capsule())
          .opacity(canMake ? 1 : 0.45)
      }
      .buttonStyle(.plain)
      .disabled(!canMake)
      .keyboardShortcut("s")
      .accessibilityLabel("Save")
    }
    .font(.system(size: 13))
    .padding(.horizontal, 22).padding(.vertical, 12)
    .background(c(.titleBar))
  }

  private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    content()
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(c(.panel), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(c(.separator)))
  }

  // MARK: One option

  private func optionRow(_ option: GameOption) -> some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(option.name).font(.system(size: 13)).foregroundStyle(c(.text))
        if let summary = summary(option.description) {
          Text(summary).font(.system(size: 11)).foregroundStyle(c(.muted)).lineLimit(2)
        }
      }
      .help(option.description)
      .accessibilityElement(children: .combine)
      Spacer(minLength: 8)
      control(option)
        .accessibilityLabel(option.name)
        .accessibilityHint(option.description)
    }
  }

  /// The description's first paragraph, which is usually one plain sentence.
  private func summary(_ description: String) -> String? {
    let first = description.components(separatedBy: "\n\n").first?.replacingOccurrences(of: "\n", with: " ") ?? ""
    return first.isEmpty ? nil : first
  }

  @ViewBuilder
  private func control(_ option: GameOption) -> some View {
    switch option.type {
    case .toggle:
      Toggle("", isOn: Binding(
        get: { value(option) == .bool(true) },
        set: { values[option.key] = .bool($0) }
      ))
      .toggleStyle(.switch).labelsHidden().controlSize(.small)
    case .choice:
      let choices = option.choices ?? []
      Picker("", selection: Binding(
        get: { choices.firstIndex { $0.value == value(option) } ?? 0 },
        set: { values[option.key] = choices[$0].value }
      )) {
        ForEach(choices.indices, id: \.self) { Text(choices[$0].label).tag($0) }
      }
      .labelsHidden().pickerStyle(.menu).fixedSize()
    case .range:
      rangeControl(option)
    case .text:
      HStack(spacing: 4) {
        TextField("", text: Binding(
          get: { if case .string(let s) = value(option) { s } else { "" } },
          set: { values[option.key] = .string($0) }
        ))
        .textFieldStyle(.roundedBorder).frame(width: 160)
        if let suggestions = option.choices, !suggestions.isEmpty {
          Menu {
            ForEach(suggestions.indices, id: \.self) { i in
              Button(suggestions[i].label) { values[option.key] = suggestions[i].value }
            }
          } label: { Image(systemName: "chevron.down") }
          .menuStyle(.borderlessButton).fixedSize()
          .accessibilityLabel("Suggestions for \(option.name)")
        }
      }
    }
  }

  private func rangeControl(_ option: GameOption) -> some View {
    let low = option.min ?? 0, high = max(option.max ?? low, low)
    let number = Binding<Int?>(
      get: { if case .int(let n) = value(option) { n } else { nil } },
      set: { if let n = $0 { values[option.key] = .int(Swift.min(Swift.max(n, low), high)) } }
    )
    let named = option.named ?? []
    let current = named.first { $0.value == value(option) }
    return HStack(spacing: 6) {
      if !named.isEmpty {
        Menu(current?.label ?? "Custom") {
          ForEach(named.indices, id: \.self) { i in
            Button(named[i].label) { values[option.key] = named[i].value }
          }
        }
        .fixedSize()
      }
      TextField("", value: number, format: .number, prompt: Text(current?.label ?? ""))
        .textFieldStyle(.roundedBorder).frame(width: 64).multilineTextAlignment(.trailing)
      Stepper("", value: Binding(get: { number.wrappedValue ?? low }, set: { number.wrappedValue = $0 }), in: low...high)
        .labelsHidden()
      Text("\(low)–\(high)").font(.system(size: 11)).foregroundStyle(c(.muted)).monospacedDigit()
    }
  }

  private func value(_ option: GameOption) -> JSONValue { values[option.key] ?? option.default }

  // MARK: Actions

  private var canMake: Bool { !busy && options?.game == game && playerNameProblem(name) == nil }

  private func choose(_ title: String) {
    guard title != game else { return }
    game = title
    options = nil
    optionsError = nil
    problem = nil
    showMore = false
    let draft = PlayerFileDraft.load(game: title, from: .standard)
    if let draft { name = draft.name }
    values = draft?.changes ?? [:]
    savedTo = draft?.savedTo
  }

  private func loadGames() async {
    guard let catalog else { gamesError = CatalogError.missingHelper.message; return }
    gamesError = nil
    do { games = try await catalog.games() } catch { gamesError = describe(error) }
  }

  private func loadOptions() async {
    guard let catalog, let game else { return }
    do {
      let loaded = try await catalog.options(for: game)
      if loaded.game == self.game { options = loaded }
    } catch {
      if game == self.game { optionsError = describe(error) }
    }
  }

  /// Asks Archipelago for the file; nil (with `problem` set) when it refuses.
  private func makeFile(_ game: String) async -> (text: String, changes: [String: JSONValue])? {
    guard let catalog, let options else { return nil }
    busy = true
    problem = nil
    defer { busy = false }
    let changes = changedOptions(values, from: options.groups)
    do {
      let text = try await catalog.playerFile(game: game, name: name, options: changes)
      return game == self.game ? (text, changes) : nil  // the player moved on to another game meanwhile
    } catch {
      if game == self.game { problem = describe(error) }
      return nil
    }
  }

  private func save(_ game: String) async {
    guard let (text, changes) = await makeFile(game) else { return }
    let panel = NSSavePanel()
    panel.nameFieldStringValue = playerFileName(name: name, game: game)
    panel.allowedContentTypes = [UTType(filenameExtension: "yaml") ?? .plainText]
    panel.message = "Save your player file, then send it to your host."
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try text.write(to: url, atomically: true, encoding: .utf8)
      savedTo = url.path
      PlayerFileDraft(name: name, changes: changes, savedTo: url.path).save(game: game, to: .standard)
    } catch {
      problem = "Couldn't save the file: \(error.localizedDescription)"
    }
  }

  private func share(_ game: String) async {
    guard let (text, changes) = await makeFile(game) else { return }
    // One folder, emptied each time, so shares don't pile up in temp.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Pallago-share")
    let url = folder.appendingPathComponent(playerFileName(name: name, game: game))
    do {
      try? FileManager.default.removeItem(at: folder)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try text.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      problem = "Couldn't prepare the file to share: \(error.localizedDescription)"
      return
    }
    PlayerFileDraft(name: name, changes: changes, savedTo: savedTo).save(game: game, to: .standard)
    guard let anchor = shareAnchor.view else { return }
    NSSharingServicePicker(items: [url]).show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
  }

  private func describe(_ error: Error) -> String {
    if let error = error as? CatalogError {
      if case .failed(let detail) = error { NSLog("Pallago catalog: %@", detail) }
      return error.message
    }
    NSLog("Pallago catalog: %@", String(describing: error))
    return CatalogError.failed("").message
  }
}

/// An invisible AppKit view behind the Share button, so the share menu can open next to it.
private struct ShareAnchor: NSViewRepresentable {
  final class Box { weak var view: NSView? }
  let box: Box

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    box.view = view
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) { box.view = nsView }
}

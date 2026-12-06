import XCTest

/// Specs 014c (notes in the Deck + note editor) and 014d (a note's direction in Study, photo on the card face).
/// Mock = `LA_CARTE_API=mock-notes`: basics serendipity (…01), la carte (…02, + back → front), ephemeral (…03) and the
/// made-up person "Ada Example" / "runs the bakery" (…11, 3 directions, person cards due first).
/// Stub = `StubDeck` notes + a made-up PNG served at `/photos/*.png` (never a real person).
final class NotesUITests: XCTestCase {
  static let person = "00000000-0000-0000-0000-000000000011"
  static let laCarte = "00000000-0000-0000-0000-000000000002"
  static let appearances: [XCUIDevice.Appearance] = [.light, .dark]

  override func setUp() {
    continueAfterFailure = true  // QA: collect every deviation and still take the later screenshots
  }

  // MARK: - 014c Deck

  /// 014c #1–#3: one row per note (4), a person row with its photo thumbnail (44 pt circle left of the text,
  /// label "Photo"), "N directions" for multi-card notes. #4: "bakery" finds the person.
  @MainActor
  func testNotesDeck_listAndSearch() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockNotes)
      openDeck(app)
      waitUntil("4 note rows") { self.rowIDs(app).count == 4 }
      XCTAssertTrue(rowIDs(app).contains(Self.person.uppercased()), "no person row: \(rowIDs(app))")
      assertPersonRow(app, Self.person, name: "Ada Example", description: "runs the bakery", state: "3 directions")
      waitForLabel(el(app, "deck.row.\(Self.laCarte).state"), "2 directions")
      snapshot("deck-notes", appearance: appearance)
      if appearance == .light {
        deckSearch(app).tap()
        deckSearch(app).typeText("bakery")
        waitUntil("only the person row") { self.rowIDs(app) == [Self.person.uppercased()] }
        snapshot("deck-notes-search", appearance: appearance)
      }
      app.terminate()
    }
  }

  // MARK: - 014c editor: create, edit, delete a person

  /// 014c #7–#13, #15, #5: new note → Person; empty person = no direction on, hint, Save off, toggles needing empty
  /// fields disabled; fill photo URL (live preview loads), name, description; pick 2 directions; save → POST /notes,
  /// row with thumbnail and "2 directions". Tap → "Edit person" (no type picker), swap a direction, edit the
  /// description, save → PATCH /notes/{id} with the full direction set. Swipe-delete → DELETE /notes/{id}, row gone.
  @MainActor
  func testNoteEditor_personCreateEditDelete() throws {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let deck = StubDeck([.init(id: "aaaaaaaa-0000-0000-0000-000000000001", front: "greeting", back: "hello")])
      let server = StubAPIServer(handler: deck.handle)
      try server.start()
      let app = launch(api: .live(server.url))
      openDeck(app)
      waitUntil("1 row") { self.rowIDs(app).count == 1 }

      // New note: Basic by default, then Person.
      el(app, "deck.add").tap()
      waitForSheet(app, "New card")
      let basic = typeSegment(app, "Basic"), person = typeSegment(app, "Person")
      XCTAssertTrue(basic.waitFor(timeout: 3), "editor.type has no Basic segment")
      XCTAssertTrue(basic.isSelected, "Basic not selected by default")
      // Spec 027 AC 9: a new basic note starts with both directions.
      XCTAssertTrue(el(app, "editor.direction.front-back").isSelected, "basic default: front-back off")
      XCTAssertTrue(el(app, "editor.direction.back-front").isSelected, "basic default: back-front off (spec 027)")
      snapshot("editor-basic-new", appearance: appearance)
      person.tap()
      waitForSheet(app, "New person")
      for field in ["photo", "name", "description"] {
        XCTAssertTrue(el(app, "editor.\(field)").exists, "editor.\(field) missing")
      }
      XCTAssertFalse(el(app, "editor.front").exists, "editor.front still shown for a person")
      let dirs = ["photo-name+description", "name-photo+description", "description-name+photo"]
      snapshot("editor-person-new", appearance: appearance)
      scrollIntoView(app, dir(app, dirs[2]))  // Form rows below the fold aren't in the tree
      for d in dirs {
        XCTAssertTrue(el(app, "editor.direction.\(d)").exists, "editor.direction.\(d) missing (spec 014c #9 id)")
        let toggle = dir(app, d)
        XCTAssertFalse(toggle.isSelected, "new person: \(d) on by default")
        XCTAssertFalse(toggle.isEnabled, "\(d) enabled while its fields are empty")
      }
      waitForLabel(el(app, "editor.directionsHint"), "Choose at least one direction")
      XCTAssertFalse(el(app, "editor.save").isEnabled, "save enabled for an empty person")
      snapshot("editor-person-new-directions", appearance: appearance)
      scrollBackIntoView(app, el(app, "editor.name"))

      type(app, "editor.name", "Sam Rivera")
      type(app, "editor.description", "runs the flower stall")
      type(app, "editor.photo", server.url + "/photos/sam.png")
      waitForLabel(el(app, "editor.photoPreview"), "Photo")  // loaded ("Photo, not loaded" on failure)
      scrollIntoView(app, dir(app, dirs[2]))
      dir(app, dirs[0]).tap()
      dir(app, dirs[2]).tap()
      XCTAssertTrue(poll(timeout: 3) { self.dir(app, dirs[0]).isSelected }, "\(dirs[0]) not on")
      XCTAssertTrue(dir(app, dirs[2]).isSelected, "\(dirs[2]) not on")
      XCTAssertFalse(dir(app, dirs[1]).isSelected, "\(dirs[1]) on without a tap")
      XCTAssertTrue(el(app, "editor.save").isEnabled, "save disabled for a complete person")
      scrollBackIntoView(app, el(app, "editor.photoPreview"))  // back to the top: photo preview in the shot
      snapshot("editor-person-filled", appearance: appearance)
      el(app, "editor.save").tap()
      waitForAbsence(editorBar(app), "editor still open after saving")

      let post = try XCTUnwrap(server.requests.last { $0.method == "POST" && StubDeck.route($0.path) == "/notes" },
                               "no POST /notes")
      let body = try json(post.body)
      XCTAssertEqual(body["type"] as? String, "person")
      let fields = body["fields"] as? [String: String] ?? [:]
      XCTAssertEqual(fields["name"], "Sam Rivera")
      XCTAssertEqual(fields["description"], "runs the flower stall")
      XCTAssertEqual(fields["photo"], server.url + "/photos/sam.png")
      XCTAssertEqual(prompts(body), [["photo"], ["description"]], "POST directions: \(post.body)")
      let id = try XCTUnwrap(deck.notes.first?.id, "stub has no person note").uppercased()
      waitUntil("person row on top") { self.rowIDs(app).first == id }
      assertPersonRow(app, id, name: "Sam Rivera", description: "runs the flower stall", state: "2 directions")
      snapshot("deck-person-added", appearance: appearance)

      // Edit: no type picker, prefilled, swap description-… for name-…, change the description.
      row(app, id).tap()
      waitForSheet(app, "Edit person")
      XCTAssertFalse(el(app, "editor.type").exists, "type picker shown when editing")
      XCTAssertEqual(el(app, "editor.name").value as? String, "Sam Rivera")
      replace(app, "editor.description", with: "sells flowers")
      scrollIntoView(app, dir(app, dirs[2]))
      XCTAssertTrue(dir(app, dirs[0]).isSelected && dir(app, dirs[2]).isSelected,
                    "existing directions not on in the editor")
      dir(app, dirs[2]).tap()
      dir(app, dirs[1]).tap()
      snapshot("editor-person-edit", appearance: appearance)
      el(app, "editor.save").tap()
      waitForAbsence(editorBar(app), "editor still open after saving the edit")
      let patch = try XCTUnwrap(server.requests.last { $0.method == "PATCH" }, "no PATCH")
      XCTAssertEqual(StubDeck.route(patch.path).lowercased(), "/notes/\(id.lowercased())")
      let patchBody = try json(patch.body)
      XCTAssertEqual((patchBody["fields"] as? [String: String])?["description"], "sells flowers")
      XCTAssertEqual(Set(prompts(patchBody)), [["photo"], ["name"]], "PATCH directions: \(patch.body)")
      waitUntil("row shows the new description") { self.rowText(app, id, "sells flowers").exists }
      waitForLabel(el(app, "deck.row.\(id).state"), "2 directions")

      // Delete (014c #5).
      row(app, id).swipeLeft()
      let delete = app.descendants(matching: .any)
        .matching(NSPredicate(format: "identifier ==[c] %@", "deck.row.\(id).delete")).firstMatch
      XCTAssertTrue(delete.waitFor(timeout: 3), "no delete swipe action")
      delete.tap()
      waitUntil("person row gone") { !self.rowIDs(app).contains(id) }
      XCTAssertTrue(poll(timeout: 3) {
        server.requests.contains { $0.method == "DELETE" && StubDeck.route($0.path).lowercased() == "/notes/\(id.lowercased())" }
      }, "no DELETE /notes/\(id)")
      XCTAssertTrue(deck.notes.isEmpty, "stub still has the person note")
      app.terminate()
      server.stop()
    }
  }

  // MARK: - 027 editor: new basic notes check both directions

  /// 027 #12: an existing one-card basic row opens with only front-back on. #8 (UI side): a new note left at its
  /// defaults closes without the discard prompt. #9: a new note has both directions on. #10: chat/cat saved with the
  /// defaults → POST /notes with both directions, row "2 directions". #11: unchecking back-front keeps front-back,
  /// save → one direction, row "New" (spec 028). #4: unchecking both → hint "Choose at least one direction", Save off.
  @MainActor
  func testNoteEditor_basicBothDirections() throws {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let existing = "aaaaaaaa-0000-0000-0000-000000000001"
      let deck = StubDeck([.init(id: existing, front: "greeting", back: "hello")])
      let server = StubAPIServer(handler: deck.handle)
      try server.start()
      let app = launch(api: .live(server.url))
      openDeck(app)
      waitUntil("1 row") { self.rowIDs(app).count == 1 }
      let frontBack = el(app, "editor.direction.front-back"), backFront = el(app, "editor.direction.back-front")

      // #12: existing one-card basic note: front-back on, back-front off; closes untouched.
      row(app, existing).tap()
      waitForSheet(app, "Edit card")
      XCTAssertTrue(frontBack.waitFor(timeout: 5), "editor.direction.front-back missing when editing")
      scrollIntoView(app, backFront)
      XCTAssertTrue(frontBack.isSelected, "existing note: front-back off")
      XCTAssertFalse(backFront.isSelected, "existing one-card note: back-front on (reverse added)")
      snapshot("editor-basic-edit-one-card", appearance: appearance)
      el(app, "editor.close").tap()
      waitForAbsence(editorBar(app), "edit sheet still open after Close with no change")

      // #8 + #9: new note, both on; Close at the defaults dismisses at once.
      el(app, "deck.add").tap()
      waitForSheet(app, "New card")
      XCTAssertTrue(frontBack.waitFor(timeout: 5), "editor.direction.front-back missing")
      scrollIntoView(app, backFront)
      XCTAssertTrue(frontBack.isSelected, "new basic: front-back off")
      XCTAssertTrue(backFront.isSelected, "new basic: back-front off (spec 027 #9)")
      el(app, "editor.close").tap()
      waitForAbsence(editorBar(app), "new note at its defaults asked to discard (spec 027 #8)")

      // #10: chat / cat with both directions → 2 directions.
      el(app, "deck.add").tap()
      waitForSheet(app, "New card")
      type(app, "editor.front", "chat")
      type(app, "editor.back", "cat")
      scrollIntoView(app, backFront)
      XCTAssertTrue(frontBack.isSelected && backFront.isSelected, "both directions not on after filling")
      snapshot("editor-basic-filled-both", appearance: appearance)
      el(app, "editor.save").tap()
      waitForAbsence(editorBar(app), "editor still open after saving chat/cat")
      let post = try XCTUnwrap(server.requests.last { $0.method == "POST" && StubDeck.route($0.path) == "/notes" },
                               "no POST /notes for chat/cat")
      XCTAssertEqual(prompts(try json(post.body)), [["front"], ["back"]], "POST directions: \(post.body)")
      waitUntil("2 rows") { self.rowIDs(app).count == 2 }
      let chat = rowIDs(app).first { $0 != existing.uppercased() } ?? ""
      waitForLabel(el(app, "deck.row.\(chat).state"), "2 directions")
      snapshot("deck-basic-two-directions", appearance: appearance)

      // #11: uncheck back-front → one card.
      el(app, "deck.add").tap()
      waitForSheet(app, "New card")
      XCTAssertTrue(backFront.waitFor(timeout: 5), "editor.direction.back-front missing")
      scrollIntoView(app, backFront)
      backFront.tap()
      XCTAssertTrue(poll(timeout: 3) { !backFront.isSelected }, "back-front still on after tapping it")
      XCTAssertTrue(frontBack.isSelected, "front-back off after unchecking back-front")
      type(app, "editor.front", "Capital of France?")
      type(app, "editor.back", "Paris")
      scrollIntoView(app, backFront)
      XCTAssertFalse(backFront.isSelected, "back-front back on after filling the fields")
      XCTAssertTrue(el(app, "editor.save").isEnabled, "save disabled with one direction and both fields")
      snapshot("editor-basic-one-direction", appearance: appearance)
      // Only `POST /notes`: the app also POSTs `/activity` (spec 029).
      let notePosts = { server.requests.filter { $0.method == "POST" && StubDeck.route($0.path) == "/notes" } }
      let posts = notePosts().count
      el(app, "editor.save").tap()
      waitForAbsence(editorBar(app), "editor still open after saving Paris")
      XCTAssertTrue(poll(timeout: 3) { notePosts().count > posts }, "no POST for Paris")
      if let last = notePosts().last {
        XCTAssertEqual(prompts(try json(last.body)), [["front"]], "POST directions: \(last.body)")
      }
      waitUntil("3 rows") { self.rowIDs(app).count == 3 }
      let paris = rowIDs(app).first { $0 != existing.uppercased() && $0 != chat } ?? ""
      // Spec 028 #11: a one-card note says "New" on the left and nothing on the right.
      waitForLabel(el(app, "deck.row.\(paris).due"), "New")
      XCTAssertFalse(el(app, "deck.row.\(paris).state").exists, "one-card note still shows deck.row.<id>.state")
      snapshot("deck-basic-one-direction", appearance: appearance)

      // #4: uncheck both → hint, Save off even with both fields filled.
      el(app, "deck.add").tap()
      waitForSheet(app, "New card")
      type(app, "editor.front", "dog")
      type(app, "editor.back", "chien")
      scrollIntoView(app, backFront)
      backFront.tap()
      frontBack.tap()
      XCTAssertTrue(poll(timeout: 3) { !frontBack.isSelected && !backFront.isSelected }, "a direction still on")
      waitForLabel(el(app, "editor.directionsHint"), "Choose at least one direction")
      XCTAssertFalse(el(app, "editor.save").isEnabled, "save enabled with no direction")
      snapshot("editor-basic-no-direction", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  // MARK: - 014d Study

  /// 014d #3–#6, #8 (mock): the person's photo → name + description card shows only the photo (no name anywhere,
  /// label "Photo"), the hint "Name and description?"; reveal shows name + description; after rating, the next
  /// card is not a sibling.
  @MainActor
  func testNotesStudy_photoPromptMock() {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let app = launch(api: .mockNotes)
      let photo = el(app, "study.photo")
      XCTAssertTrue(photo.waitFor(timeout: 10), "first card has no study.photo")
      XCTAssertEqual(photo.label, "Photo")
      XCTAssertTrue(el(app, "study.front").frame.contains(photo.frame), "photo not inside study.front")
      XCTAssertEqual(photo.frame.midX, app.windows.firstMatch.frame.midX, accuracy: 1, "photo not centered")
      // Size (240 x 300 pt) is checked on the screenshot: the element's frame is 300 x 302, wider than the drawn photo.
      assertNoText(app, ["Ada Example", "runs the bakery"], "before reveal")
      assertNoURL(app)
      waitForLabel(el(app, "study.answerHint"), "Name and description?")
      snapshot("study-person-photo", appearance: appearance)

      el(app, "study.reveal").tap()
      assertTexts(app, in: "study.back", ["Ada Example", "runs the bakery"])
      XCTAssertEqual(el(app, "study.photo").frame, photo.frame, "photo moved on reveal")
      assertNoURL(app)
      snapshot("study-person-photo-revealed", appearance: appearance)

      el(app, "study.rate.good").tap()
      XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 5), "no next card")
      XCTAssertFalse(el(app, "study.photo").exists, "next card is a photo card (sibling not buried)")
      assertNoText(app, ["Ada Example", "runs the bakery"], "next card after rating the person")
      snapshot("study-after-person", appearance: appearance)
      app.terminate()
    }
  }

  /// 014d #1, #3, #6 (stub): description → name + photo shows the description, then the photo image (not the URL)
  /// plus the name; a photo → name + description card whose description is empty shows only the name after
  /// reveal (no empty block, no URL text).
  @MainActor
  func testNotesStudy_photoAnswerAndEmptyFieldSkipped() throws {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let server = StubAPIServer()
      try server.start()  // first: the photo URLs need its port
      let base = Date(timeIntervalSince1970: 1_767_225_600)
      let photoURL = server.url + "/photos/lee.png"
      let sam = StubDeck.Note(type: "person", fields: [
        "photo": server.url + "/photos/sam.png", "name": "Sam Rivera", "description": "runs the flower stall"],
        cards: [.init(prompt: ["description"], answer: ["name", "photo"], due: base)])
      let lee = StubDeck.Note(type: "person", fields: ["photo": photoURL, "name": "Lee Park"],
                              cards: [.init(prompt: ["photo"], answer: ["name", "description"],
                                            due: base.addingTimeInterval(60))])
      let deck = StubDeck([], notes: [sam, lee])
      server.handler = deck.handle
      let app = launch(api: .live(server.url))

      // description → name + photo
      XCTAssertTrue(el(app, "study.reveal").waitFor(timeout: 10), "no card")
      assertTexts(app, in: "study.front", ["runs the flower stall"])
      XCTAssertFalse(el(app, "study.photo").exists, "photo shown before reveal on a description prompt")
      el(app, "study.reveal").tap()
      let photo = el(app, "study.photo")
      XCTAssertTrue(photo.waitFor(timeout: 5), "no study.photo in the answer")
      waitForLabel(photo, "Photo")  // loaded
      Thread.sleep(forTimeInterval: 0.8)  // 014d: the reveal moves the prompt (0.35 s) and fades the rows in; read frames after it
      let prompt = app.staticTexts["runs the flower stall"].frame
      // 014d design 2026-11-22: every direction ends as photo, name, description (the prompt moves under the photo).
      XCTAssertLessThan(photo.frame.maxY, prompt.minY, "answer photo not above the description prompt")
      assertTexts(app, in: "study.back", ["Sam Rivera"])
      assertNoURL(app)
      snapshot("study-person-description", appearance: appearance)
      el(app, "study.rate.good").tap()

      // photo → name + (empty) description
      XCTAssertTrue(poll(timeout: 10) { self.el(app, "study.photo").exists && self.el(app, "study.reveal").exists },
                    "photo prompt card not shown")
      waitForLabel(el(app, "study.photo"), "Photo")
      assertNoText(app, ["Lee Park"], "before reveal")
      assertNoURL(app)
      el(app, "study.reveal").tap()
      assertTexts(app, in: "study.back", ["Lee Park"])
      let backTexts = el(app, "study.back").staticTexts.allElementsBoundByIndex.filter { !$0.label.isEmpty }
      XCTAssertEqual(backTexts.map(\.label), ["Lee Park"], "answer shows more than the non-empty fields")
      assertNoURL(app)
      snapshot("study-person-empty-description", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  /// Stub server: a photo over 300 KB (more than one socket buffer) reaches the client whole and the person card
  /// shows it (not the grey loading fill, not the "not loaded" symbol).
  @MainActor
  func testNotesStudy_largePhotoLoads() throws {
    XCTAssertGreaterThan(StubPhoto.largeJPEG.count, 300_000, "test photo too small to prove anything")
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let server = StubAPIServer(handler: StubDeck([]).handle)
      try server.start()
      let photoURL = server.url + "/photos/large-ada.jpg"

      // The bytes, straight from the runner: every one arrives.
      let (received, _) = try awaitData(URL(string: photoURL)!)
      XCTAssertEqual(received.count, StubPhoto.largeJPEG.count, "photo body cut short")
      XCTAssertEqual(received, StubPhoto.largeJPEG, "photo body differs")

      // On screen: the person card shows the photo.
      let note = StubDeck.Note(type: "person", fields: ["photo": photoURL, "name": "Ada Example"],
                               cards: [.init(prompt: ["photo"], answer: ["name", "description"],
                                             due: Date(timeIntervalSince1970: 1_767_225_600))])
      server.handler = StubDeck([], notes: [note]).handle
      let app = launch(api: .live(server.url))
      let photo = el(app, "study.photo")
      XCTAssertTrue(photo.waitFor(timeout: 10), "no study.photo")
      XCTAssertTrue(poll(timeout: 10) { Self.lumaSpread(photo.screenshot().image) > 40 },
                    "photo not drawn (luma spread \(Self.lumaSpread(photo.screenshot().image)))")
      XCTAssertEqual(photo.label, "Photo", "photo reported as not loaded")
      snapshot("study-person-large-photo", appearance: appearance)
      app.terminate()
      server.stop()
    }
  }

  /// GET from the runner itself, waiting for the whole body.
  private func awaitData(_ url: URL) throws -> (Data, URLResponse?) {
    let done = expectation(description: "GET \(url.path)")
    nonisolated(unsafe) var result: (Data?, URLResponse?, Error?)
    URLSession.shared.dataTask(with: url) { data, response, error in
      result = (data, response, error)
      done.fulfill()
    }.resume()
    wait(for: [done], timeout: liveRequestTimeout)
    if let error = result.2 { throw error }
    return (result.0 ?? Data(), result.1)
  }

  /// Standard deviation of the luma (0–255) over every pixel: ≈ 0 for the flat loading fill, high for the noise photo.
  static func lumaSpread(_ image: UIImage) -> Double {
    guard let cg = image.cgImage else { return 0 }
    let w = cg.width, h = cg.height
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
      guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard drawn else { return 0 }
    var sum = 0.0, sumSquares = 0.0
    for i in stride(from: 0, to: pixels.count, by: 4) {
      let luma = 0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])
      sum += luma
      sumSquares += luma * luma
    }
    let n = Double(w * h)
    return (sumSquares / n - (sum / n) * (sum / n)).squareRoot()
  }

  // MARK: - 014d person card text (design 2026-11-22)

  /// Made-up people, one note each (no sibling burying): every direction, short and long descriptions.
  static let longDescription = "coaches the under-twelve football team on Saturday mornings and keeps the club's kit in "
    + "a shed behind the bakery"

  enum PersonPrompt { case photo, name, description }

  struct PersonCase {
    var tag: String
    var name: String
    var description: String
    var prompt: PersonPrompt
    var long: Bool { description == NotesUITests.longDescription }
  }

  static let personCases: [PersonCase] = [
    .init(tag: "photo", name: "Mia Stone", description: "runs the bakery", prompt: .photo),
    .init(tag: "name", name: "Theo Lane", description: "teaches piano", prompt: .name),
    .init(tag: "description-prompt", name: "Nora Vale", description: "repairs bicycles", prompt: .description),
    .init(tag: "long-description-prompt", name: "Iris Moreau", description: longDescription, prompt: .description),
    .init(tag: "photo-long", name: "Owen Hart", description: longDescription, prompt: .photo),
    .init(tag: "name-long", name: "Lena Brook", description: longDescription, prompt: .name),
  ]

  /// A stub deck of person notes, due in `cases` order, photos from the stub server.
  @MainActor
  private func personDeck(_ server: StubAPIServer, _ cases: [PersonCase]) -> StubDeck {
    let base = Date(timeIntervalSince1970: 1_767_225_600)
    let notes = cases.enumerated().map { i, c -> StubDeck.Note in
      let fields: [String: String] = ["photo": server.url + "/photos/p\(i).png", "name": c.name,
                                      "description": c.description]
      let (prompt, answer): ([String], [String]) = switch c.prompt {
      case .photo: (["photo"], ["name", "description"])
      case .name: (["name"], ["photo", "description"])
      case .description: (["description"], ["name", "photo"])
      }
      return StubDeck.Note(type: "person", fields: fields,
                           cards: [.init(prompt: prompt, answer: answer, state: "review",
                                         due: base.addingTimeInterval(Double(i) * 60))])
    }
    return StubDeck([], notes: notes)
  }

  private func text(_ app: XCUIApplication, _ label: String) -> XCUIElement {
    app.staticTexts.matching(NSPredicate(format: "label == %@", label)).firstMatch
  }

  /// 014d "Person card text" + "Text prompt: the question moves on reveal", Acceptance (QA), every direction,
  /// short and long descriptions, light + dark: hint/name/description/photo centred on `study.card` (± 1 pt);
  /// photo prompt: photo frame unchanged on reveal and `study.back` top = the hint's former top; text prompt: the
  /// prompt group then the revealed group vertically centred in `study.card`, `study.front` kept on the prompt;
  /// order photo, name, description; hint gone; a 3+-line description in a block centred on the photo, ≤ 288 pt.
  ///
  /// Spec 017 #17 (b), (c), light, dark and forest: before reveal a text prompt is `ink`; after reveal the prompt row
  /// is `recededInk` and the other text rows `ink`; a photo prompt's name and description are both `ink`. The photo
  /// is never dimmed: its mean colour is the same before and after reveal and on every card (same stub image).
  @MainActor
  func testNotesStudy_personTextLayout() throws {
    var photoRef: RGB?
    for look in Self.looks {
      XCUIDevice.shared.appearance = look.appearance
      let server = StubAPIServer()
      try server.start()
      let deck = personDeck(server, Self.personCases)
      server.handler = deck.handle
      let app = launch(api: .live(server.url), theme: look.theme)
      for c in Self.personCases {
        XCTContext.runActivity(named: "\(c.tag) \(look.name)") { _ in
          checkPersonCard(app, c, look: look, photoRef: &photoRef)
        }
        el(app, "study.rate.good").tap()
      }
      app.terminate()
      server.stop()
    }
  }

  /// Spec 017 #17: theme argument, device appearance, palette, `recededInk`, name (forest shots get a `-forest` infix).
  struct Look {
    var theme: String, appearance: XCUIDevice.Appearance, palette: Palette, receded: RGB, name: String
    var suffix: String { theme == "forest" ? "-forest" : "" }
  }
  static let looks: [Look] = [
    .init(theme: "system", appearance: .light, palette: .light, receded: RGB(0x8A, 0x8A, 0x88), name: "light"),
    .init(theme: "system", appearance: .dark, palette: .dark, receded: RGB(0x8A, 0x8A, 0x88), name: "dark"),
    .init(theme: "forest", appearance: .light, palette: .forest, receded: RGB(0x83, 0x93, 0x8A), name: "forest"),
  ]

  /// The most common colour among pixels far from `bg` in `rect` (glyph cores; anti-aliased edges are minor).
  private func inkColour(_ probe: ColorProbe, _ rect: CGRect, bg: RGB) -> RGB {
    var counts: [Int: Int] = [:]
    for c in probe.colors(in: rect, step: 1.0 / 3) where c.distance(to: bg) > 90 {
      counts[(c.r << 16) | (c.g << 8) | c.b, default: 0] += 1
    }
    guard let key = counts.max(by: { $0.value < $1.value })?.key else { return bg }
    return RGB(key >> 16, (key >> 8) & 0xFF, key & 0xFF)
  }

  /// Mean colour of the photo (inset 8 pt, clear of the rounded corners).
  private func meanColour(_ probe: ColorProbe, _ rect: CGRect) -> RGB {
    let px = probe.colors(in: rect.insetBy(dx: 8, dy: 8), step: 1)
    let n = max(px.count, 1)
    return RGB(px.map(\.r).reduce(0, +) / n, px.map(\.g).reduce(0, +) / n, px.map(\.b).reduce(0, +) / n)
  }

  @MainActor
  private func checkPersonCard(_ app: XCUIApplication, _ c: PersonCase, look: Look, photoRef: inout RGB?) {
    let ctx = "\(c.tag) \(look.name)", appearance = look.appearance
    let hint = el(app, "study.answerHint")
    let front = el(app, "study.front")
    let card = el(app, "study.card")
    let promptLabel = c.prompt == .name ? c.name : c.description
    switch c.prompt {
    case .photo:
      XCTAssertTrue(poll(timeout: 10) { self.el(app, "study.photo").exists && self.el(app, "study.reveal").exists },
                    "\(ctx): photo prompt not shown")
      waitForLabel(el(app, "study.photo"), "Photo")
    case .name, .description:
      XCTAssertTrue(text(app, promptLabel).waitFor(timeout: 10), "\(ctx): prompt '\(promptLabel)' not shown")
      XCTAssertFalse(el(app, "study.photo").exists, "\(ctx): photo before reveal on a text prompt")
    }
    XCTAssertTrue(hint.waitFor(timeout: 5), "\(ctx): no study.answerHint")
    Thread.sleep(forTimeInterval: 0.5)  // the card's entrance settles
    let cardF = card.frame, hintF = hint.frame, frontF = front.frame
    let photoBefore = c.prompt == .photo ? el(app, "study.photo").frame : .null
    XCTContext.runActivity(named: "before: card \(cardF) front \(frontF) hint \(hintF) photo \(photoBefore)") { _ in }
    XCTAssertEqual(hintF.midX, cardF.midX, accuracy: 1, "\(ctx): hint not centred \(hintF) in card \(cardF)")
    if c.prompt != .photo {
      XCTAssertTrue(front.frame.contains(text(app, promptLabel).frame.insetBy(dx: 1, dy: 1)),
                    "\(ctx): prompt text not in study.front")
      let group = frontF.union(hintF)
      XCTAssertEqual(group.midY, cardF.midY, accuracy: 1, "\(ctx): prompt group \(group) not vertically centred in \(cardF)")
      XCTAssertGreaterThan(hintF.minY, frontF.maxY, "\(ctx): hint not under the prompt")
    } else {
      XCTAssertEqual(photoBefore.midX, cardF.midX, accuracy: 1, "\(ctx): photo not centred")
      XCTAssertGreaterThan(hintF.minY, photoBefore.maxY, "\(ctx): hint not under the photo")
    }
    let probe0 = ColorProbe(screenOf: app)
    let bg = probe0.color(at: CGPoint(x: cardF.minX - 8, y: cardF.midY))
    var photoMeanBefore: RGB?
    if c.prompt == .photo {
      photoMeanBefore = meanColour(probe0, photoBefore)
    } else {
      let before = inkColour(probe0, text(app, promptLabel).frame, bg: bg)
      XCTContext.runActivity(named: "QA017-17 \(ctx) prompt before \(before) bg \(bg)") { _ in }
      XCTAssertTrue(before.isClose(to: look.palette.ink, tolerance: 3), "\(ctx): prompt before reveal \(before), not ink")
    }
    snapshot("study-person-\(c.tag)\(look.suffix)", appearance: appearance)

    el(app, "study.reveal").tap()
    XCTAssertTrue(text(app, c.name).waitFor(timeout: 5), "\(ctx): name not shown after reveal")
    XCTAssertTrue(text(app, c.description).waitFor(timeout: 5), "\(ctx): description not shown after reveal")
    let photo = el(app, "study.photo")
    XCTAssertTrue(photo.waitFor(timeout: 5), "\(ctx): no photo after reveal")
    waitForLabel(photo, "Photo")
    Thread.sleep(forTimeInterval: 0.8)  // reveal animation (0.35 s) + inserted rows' fade done
    XCTAssertTrue(!hint.exists || !hint.isHittable, "\(ctx): hint still there after reveal")
    let back = el(app, "study.back").frame, photoF = photo.frame
    let nameF = text(app, c.name).frame, descF = text(app, c.description).frame
    let frontAfter = el(app, "study.front")
    XCTContext.runActivity(named: "after: back \(back) photo \(photoF) name \(nameF) desc \(descF) front \(frontAfter.frame)") { _ in }

    // study.front stays on the prompt field (text prompts), the inserted rows are study.back + study.photo.
    if c.prompt != .photo {
      XCTAssertTrue(frontAfter.frame.insetBy(dx: -1, dy: -1).contains(text(app, promptLabel).frame),
                    "\(ctx): study.front \(frontAfter.frame) no longer holds the prompt '\(promptLabel)'")
    }
    // Order: photo, name, description.
    XCTAssertLessThanOrEqual(photoF.maxY, nameF.minY + 1, "\(ctx): name not under the photo")
    XCTAssertLessThanOrEqual(nameF.maxY, descF.minY + 1, "\(ctx): description not under the name")
    // Centring on the column.
    XCTAssertEqual(photoF.midX, cardF.midX, accuracy: 1, "\(ctx): photo not centred after reveal")
    XCTAssertEqual(nameF.midX, cardF.midX, accuracy: 1, "\(ctx): name not centred \(nameF)")
    if !c.long {
      XCTAssertEqual(descF.midX, photoF.midX, accuracy: 1, "\(ctx): description not centred on the photo \(descF)")
      XCTAssertEqual(back.midX, photoF.midX, accuracy: 1, "\(ctx): study.back not centred on the photo \(back)")
      XCTAssertEqual(back.midX, cardF.midX, accuracy: 1, "\(ctx): study.back not centred on the card \(back)")
    } else {
      // 014d "Caption alignment and spacing" (2026-11-25): the caption block (240 + 2 × 24 = 288 pt) is centred on
      // the photo and every line is centred in it (per-line ink centres measured on the screenshot, QA report).
      XCTAssertEqual(descF.midX, photoF.midX, accuracy: 1, "\(ctx): caption block not centred on the photo \(descF)")
      XCTAssertLessThanOrEqual(descF.width, photoF.width + 48 + 1, "\(ctx): caption wider than the block \(descF)")
      XCTAssertGreaterThan(descF.height, 60, "\(ctx): long description not 3+ lines \(descF)")
    }
    switch c.prompt {
    case .photo:
      XCTAssertEqual(photoF, photoBefore, "\(ctx): photo moved on reveal")
      XCTAssertEqual(back.minY, hintF.minY, accuracy: 1, "\(ctx): study.back top \(back.minY) ≠ hint's former top \(hintF.minY)")
    case .name, .description:
      let group = CGRect(x: cardF.minX, y: photoF.minY, width: 1, height: max(back.maxY, frontAfter.frame.maxY) - photoF.minY)
      XCTAssertEqual(group.midY, cardF.midY, accuracy: 1, "\(ctx): revealed group \(group.minY)…\(group.maxY) not vertically centred in \(cardF)")
    }
    // Spec 017 #17 (b), (c): colours after reveal; the photo is never dimmed.
    let probe = ColorProbe(screenOf: app)
    let nameC = inkColour(probe, nameF, bg: bg), descC = inkColour(probe, descF, bg: bg)
    let photoMean = meanColour(probe, photoF)
    XCTContext.runActivity(named: "QA017-17 \(ctx) after: name \(nameC) description \(descC) photo mean \(photoMean) before \(photoMeanBefore.map(\.description) ?? "-") ref \(photoRef.map(\.description) ?? "-")") { _ in }
    let ink = look.palette.ink, receded = look.receded
    let (nameExpected, descExpected) = switch c.prompt {
    case .photo: (ink, ink)
    case .name: (receded, ink)
    case .description: (ink, receded)
    }
    XCTAssertTrue(nameC.isClose(to: nameExpected, tolerance: 3), "\(ctx): name \(nameC), expected \(nameExpected)")
    XCTAssertTrue(descC.isClose(to: descExpected, tolerance: 3), "\(ctx): description \(descC), expected \(descExpected)")
    if let before = photoMeanBefore {
      XCTAssertTrue(photoMean.isClose(to: before, tolerance: 2), "\(ctx): photo changed on reveal \(before) → \(photoMean)")
    }
    if let ref = photoRef {
      XCTAssertTrue(photoMean.isClose(to: ref, tolerance: 3), "\(ctx): photo mean \(photoMean) vs first card's \(ref) (dimmed?)")
    } else {
      photoRef = photoMean
    }
    snapshot("study-person-\(c.tag)\(look.suffix)-revealed", appearance: appearance)
  }

  // MARK: - 014d caption alignment and spacing (design 2026-11-25)

  static let longName = "Maximilian Alexander Whitfield-Montgomery"

  struct CaptionCase {
    var tag: String
    var name: String
    var description: String
    var photo: Bool
    var prompt: PersonPrompt
  }

  /// With and without a photo, 1-line and 3-line descriptions, a name that wraps to two lines.
  static let captionCases: [CaptionCase] = [
    .init(tag: "photo-short", name: "Mia Stone", description: "runs the bakery", photo: true, prompt: .name),
    .init(tag: "photo-long", name: "Owen Hart", description: longDescription, photo: true, prompt: .name),
    .init(tag: "nophoto-short", name: "Theo Lane", description: "teaches piano", photo: false, prompt: .name),
    .init(tag: "nophoto-long", name: "Lena Brook", description: longDescription, photo: false, prompt: .description),
    .init(tag: "longname-photo", name: longName, description: longDescription, photo: true, prompt: .photo),
    .init(tag: "longname-nophoto", name: longName, description: "repairs bicycles", photo: false, prompt: .description),
  ]

  /// 014d "Caption alignment and spacing" (2026-11-25), light + dark: on the revealed person card, with and without a
  /// photo, short and 3-line descriptions, a wrapping name: name and description centred on one axis (the photo's
  /// midX, else the card's, ± 1 pt), both ≤ 288 pt wide (spec 042: without a photo the description
  /// uses the full column, centred ± 4 pt), name → description `Theme.Spacing.s` (8 ± 1 pt), photo → name
  /// `Theme.Spacing.m` (16 ± 1 pt). Per-line ink centring is measured on the screenshots (QA report).
  @MainActor
  func testNotesStudy_personCaption() throws {
    for appearance in Self.appearances {
      XCUIDevice.shared.appearance = appearance
      let server = StubAPIServer()
      try server.start()
      let base = Date(timeIntervalSince1970: 1_767_225_600)
      let notes = Self.captionCases.enumerated().map { i, c -> StubDeck.Note in
        var fields = ["name": c.name, "description": c.description]
        if c.photo { fields["photo"] = server.url + "/photos/c\(i).png" }
        let (prompt, answer): ([String], [String]) = switch c.prompt {
        case .photo: (["photo"], ["name", "description"])
        case .name: (["name"], ["photo", "description"])
        case .description: (["description"], ["name", "photo"])
        }
        return StubDeck.Note(type: "person", fields: fields,
                             cards: [.init(prompt: prompt, answer: answer, state: "review",
                                           due: base.addingTimeInterval(Double(i) * 60))])
      }
      server.handler = StubDeck([], notes: notes).handle
      let app = launch(api: .live(server.url))
      for c in Self.captionCases {
        XCTContext.runActivity(named: "\(c.tag) \(appearance == .dark ? "dark" : "light")") { _ in
          checkCaption(app, c, appearance: appearance)
        }
        el(app, "study.rate.good").tap()
      }
      app.terminate()
      server.stop()
    }
  }

  @MainActor
  private func checkCaption(_ app: XCUIApplication, _ c: CaptionCase, appearance: XCUIDevice.Appearance) {
    let ctx = c.tag
    let reveal = el(app, "study.reveal")
    XCTAssertTrue(reveal.waitFor(timeout: 10), "\(ctx): no card")
    if c.prompt == .photo { waitForLabel(el(app, "study.photo"), "Photo") }
    Thread.sleep(forTimeInterval: 0.5)
    reveal.tap()
    XCTAssertTrue(text(app, c.name).waitFor(timeout: 5), "\(ctx): name not shown after reveal")
    XCTAssertTrue(text(app, c.description).waitFor(timeout: 5), "\(ctx): description not shown after reveal")
    let photo = el(app, "study.photo")
    if c.photo {
      XCTAssertTrue(photo.waitFor(timeout: 5), "\(ctx): no photo after reveal")
      waitForLabel(photo, "Photo")
    }
    Thread.sleep(forTimeInterval: 0.8)  // reveal (0.35 s) + inserted rows' fade
    snapshot("study-caption-\(c.tag)-revealed", appearance: appearance)

    let cardF = el(app, "study.card").frame
    let nameF = text(app, c.name).frame, descF = text(app, c.description).frame
    let photoF = c.photo ? photo.frame : .null
    XCTContext.runActivity(named: "frames: card \(cardF) photo \(photoF) name \(nameF) desc \(descF)") { _ in }
    if !c.photo { XCTAssertFalse(photo.exists, "\(ctx): photo shown on a note without one") }
    let axis = c.photo ? photoF.midX : cardF.midX
    XCTAssertEqual(nameF.midX, axis, accuracy: 1, "\(ctx): name \(nameF) not centred on x \(axis)")
    XCTAssertLessThanOrEqual(nameF.width, 288 + 1, "\(ctx): name wider than the caption block \(nameF)")
    if c.photo {
      XCTAssertEqual(descF.midX, axis, accuracy: 1, "\(ctx): description \(descF) not centred on x \(axis)")
      XCTAssertLessThanOrEqual(descF.width, 288 + 1, "\(ctx): description wider than the caption block \(descF)")
    } else {
      // Spec 042: with no photo row the description is not a caption; it uses the full column, block centred ± 4 pt.
      XCTAssertEqual(descF.midX, axis, accuracy: 4, "\(ctx): description \(descF) not centred on x \(axis)")
      XCTAssertGreaterThanOrEqual(descF.minX, cardF.minX, "\(ctx): description \(descF) overflows the card \(cardF)")
      XCTAssertLessThanOrEqual(descF.maxX, cardF.maxX, "\(ctx): description \(descF) overflows the card \(cardF)")
      if c.description == Self.longDescription {
        XCTAssertGreaterThan(descF.width, 288 + 1, "\(ctx): long description kept the caption width \(descF) (042: full column)")
      }
    }
    XCTAssertEqual(descF.minY - nameF.maxY, 8, accuracy: 1, "\(ctx): name → description gap \(descF.minY - nameF.maxY) ≠ s (8)")
    if c.photo {
      XCTAssertEqual(nameF.minY - photoF.maxY, 16, accuracy: 1, "\(ctx): photo → name gap \(nameF.minY - photoF.maxY) ≠ m (16)")
    }
    if c.name == Self.longName {
      XCTAssertGreaterThan(nameF.height, 40, "\(ctx): long name doesn't wrap \(nameF)")
    }
    if c.description == Self.longDescription {
      XCTAssertGreaterThan(descF.height, 60, "\(ctx): long description not 3+ lines \(descF)")
    }
  }

  /// 014d Motion: the name-prompt and long-description-prompt reveals for a `--record` clip (light). Pauses around
  /// each tap so the clip shows the still states; timings in the activity names (seconds since the test began).
  @MainActor
  func testNotesStudy_personRevealMotion() throws {
    try recordPersonReveals(reduceMotion: false)
  }

  /// Same with Reduce Motion on (Settings › Accessibility › Motion, set back off at the end): cross-fade in place.
  @MainActor
  func testNotesStudy_personRevealMotionReduced() throws {
    setReduceMotion(true)
    defer { setReduceMotion(false) }
    try recordPersonReveals(reduceMotion: true)
  }

  @MainActor
  private func recordPersonReveals(reduceMotion: Bool) throws {
    XCUIDevice.shared.appearance = .light
    let cases = Self.personCases.filter { $0.tag == "name" || $0.tag == "long-description-prompt" }
    let server = StubAPIServer()
    try server.start()
    server.handler = personDeck(server, cases).handle
    let app = launch(api: .live(server.url))
    let start = Date()
    let suffix = reduceMotion ? "-reduce-motion" : ""
    for c in cases {
      let prompt = c.prompt == .name ? c.name : c.description
      XCTAssertTrue(text(app, prompt).waitFor(timeout: 10), "\(c.tag): prompt not shown")
      Thread.sleep(forTimeInterval: 1.5)
      if reduceMotion {
        // AC5: the composition layer (laid out before reveal) is hidden from the accessibility tree until reveal.
        XCTAssertFalse(el(app, "study.photo").exists, "\(c.tag): answer layer's photo in the tree before reveal")
        let other = c.prompt == .name ? c.description : c.name
        XCTAssertFalse(text(app, other).exists, "\(c.tag): answer '\(other)' in the tree before reveal")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", prompt)).count, 1,
                       "\(c.tag): the prompt is in the tree twice before reveal: \(frames(app, prompt))")
      }
      let promptBefore = text(app, prompt).frame
      XCTContext.runActivity(named: String(format: "reveal %@ at %.2f s", c.tag, Date().timeIntervalSince(start))) { _ in }
      el(app, "study.reveal").tap()
      Thread.sleep(forTimeInterval: 1.5)
      let promptAfter = text(app, prompt).frame
      XCTContext.runActivity(named: "\(c.tag) prompt \(promptBefore) → \(promptAfter)") { _ in }
      XCTAssertNotEqual(promptBefore.minY, promptAfter.minY, "\(c.tag): the prompt didn't move into the composition")
      // AC5: after reveal the hint is gone and (Reduce Motion) the question layer is hidden: one copy of the prompt.
      XCTAssertTrue(!el(app, "study.answerHint").exists || !el(app, "study.answerHint").isHittable,
                    "\(c.tag): hint still there after reveal: \(el(app, "study.answerHint").frame)")
      XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", prompt)).count, 1,
                     "\(c.tag): the prompt is in the tree twice after reveal: \(frames(app, prompt))")
      // Spec 017 #17 (e): Reduce Motion ends in the colours of (b).
      let probe = ColorProbe(screenOf: app)
      let bg = probe.color(at: CGPoint(x: el(app, "study.card").frame.minX - 8, y: el(app, "study.card").frame.midY))
      let promptC = inkColour(probe, promptAfter, bg: bg)
      let other = c.prompt == .name ? c.description : c.name
      let otherC = inkColour(probe, text(app, other).frame, bg: bg)
      XCTContext.runActivity(named: "QA017-17 \(c.tag)\(suffix): prompt \(promptC) other \(otherC)") { _ in }
      XCTAssertTrue(promptC.isClose(to: RGB(0x8A, 0x8A, 0x88), tolerance: 3), "\(c.tag)\(suffix): prompt \(promptC), not recededInk")
      XCTAssertTrue(otherC.isClose(to: Palette.light.ink, tolerance: 3), "\(c.tag)\(suffix): \(other) \(otherC), not ink")
      snapshot("study-person-motion-\(c.tag)\(suffix)", appearance: .light)
      el(app, "study.rate.good").tap()
    }
    app.terminate()
    server.stop()
  }

  /// Frames of every static text labelled `label` (to locate duplicates in the accessibility tree).
  @MainActor
  private func frames(_ app: XCUIApplication, _ label: String) -> [CGRect] {
    app.staticTexts.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.map(\.frame)
  }

  // MARK: - Live API

  /// 014c #17: create a person with 2 directions in the app → `GET /notes` has it with 2 cards; delete it from the
  /// deck → `GET /notes/{id}` is 404. Net zero on the seeded deck (runs before Study's live flow).
  @MainActor
  func testNoteEditor_personCreateDelete_liveAPI() throws {
    let url = try liveURL("LA_CARTE_API_URL")
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    openDeck(app)
    waitUntil("seeded rows") { !self.rowIDs(app).isEmpty }
    el(app, "deck.add").tap()
    waitForSheet(app, "New card")
    typeSegment(app, "Person").tap()
    waitForSheet(app, "New person")
    type(app, "editor.name", "Robin Vale")
    type(app, "editor.description", "e2e test person")
    scrollIntoView(app, dir(app, "description-name+photo"))
    dir(app, "name-photo+description").tap()
    dir(app, "description-name+photo").tap()
    el(app, "editor.save").tap()
    // A live POST, then the sheet's dismissal: on a loaded CI runner (≈ 1 s per query) 5 s wasn't enough
    // (CI 47590676673: still open after 5 s, closed and the row shown ~3 s later).
    waitForAbsence(editorBar(app), timeout: 15, "editor still open after saving")

    let notes = try liveJSON(url + "/notes?query=robin%20vale") as? [[String: Any]] ?? []
    XCTAssertEqual(notes.count, 1, "GET /notes: \(notes)")
    let note = try XCTUnwrap(notes.first)
    let id = try XCTUnwrap(note["id"] as? String)
    XCTAssertEqual(note["type"] as? String, "person")
    XCTAssertEqual((note["cards"] as? [Any])?.count, 2, "cards: \(note)")
    waitUntil("new row") { self.rowIDs(app).contains(id.uppercased()) }
    snapshot("deck-person-live", appearance: .light)

    row(app, id).swipeLeft()
    let delete = app.descendants(matching: .any)
      .matching(NSPredicate(format: "identifier ==[c] %@", "deck.row.\(id).delete")).firstMatch
    XCTAssertTrue(delete.waitFor(timeout: 3), "no delete swipe action")
    delete.tap()
    waitUntil("row gone") { !self.rowIDs(app).contains(id.uppercased()) }
    XCTAssertTrue(poll(timeout: 5) { self.liveStatus(url + "/notes/\(id)") == 404 }, "GET /notes/\(id) is not 404")
  }

  /// 014d #3 + #11 on the empty API, as amended by 015b #13/#14: a person posted via `POST /notes` with an
  /// unreachable photo URL and 2 directions; the photo-prompt card is skipped (auto-reported), the description card
  /// shows the placeholder ("Photo, not loaded") in its answer and is rated; then nothing is due. The note is deleted again, so Study's empty-deck live check still holds.
  @MainActor
  func testNotesStudy_unreachablePhoto_liveAPI() throws {
    let url = try liveURL("LA_CARTE_EMPTY_API_URL")
    let body = #"{"type":"person","fields":{"photo":"http://127.0.0.1:9/nobody.png","name":"Robin Vale","#
      + #""description":"e2e test person"},"directions":[{"prompt":["photo"]},{"prompt":["description"]}]}"#
    let created = try XCTUnwrap(liveJSON(url + "/notes", method: "POST", body: body) as? [String: Any])
    let id = try XCTUnwrap(created["id"] as? String, "POST /notes: \(created)")
    // A teardown block, not `defer`: a failed assertion (continueAfterFailure = false) skips `defer`, and the
    // leftover note would break the next tests on the empty API.
    addTeardownBlock { _ = self.liveStatus(url + "/notes/\(id)", method: "DELETE") }
    XCUIDevice.shared.appearance = .light
    let app = launch(api: .live(url))
    // Spec 015b #13/#14 (amended): the photo → name card can't be asked, so it's skipped and reported
    // (broken_photo, held); the description card shows the placeholder in its answer, and is reported too.
    // The photo → name card comes first; the description card only shows once that photo has failed (CardPhoto's
    // 10 s timeout at worst) and the card is skipped. `study.reveal` already exists under the hidden photo card, so
    // wait for the description card's own text, with room for that timeout on a slow runner (CI 47111113944: blank
    // screen until ~30 s after launch, 8 s accessibility stalls).
    let prompt = app.staticTexts.matching(NSPredicate(format: "label == %@", "e2e test person")).firstMatch
    XCTAssertTrue(prompt.waitFor(timeout: 40), "the description card never showed")
    assertTexts(app, in: "study.front", ["e2e test person"])
    el(app, "study.reveal").tap()
    waitForLabel(el(app, "study.photo"), "Photo, not loaded", timeout: 15)
    snapshot("study-photo-failed", appearance: .light)
    el(app, "study.rate.good").tap()
    _ = el(app, "study.message").waitFor(timeout: 10)
    let due = try liveJSON(url + "/cards/due") as? [Any] ?? []
    XCTAssertTrue(due.isEmpty, "a broken-photo card still due: \(due)")
    snapshot("study-person-live-done", appearance: .light)
  }

  // MARK: - Helpers

  private func liveURL(_ name: String) throws -> String {
    guard let url = ProcessInfo.processInfo.environment[name], !url.isEmpty else {
      throw XCTSkip("\(name) not set — run scripts/e2e.sh")
    }
    return url
  }

  private func liveRequest(_ url: String, method: String = "GET", body: String? = nil) -> (Int, Data?) {
    var request = URLRequest(url: URL(string: url)!)
    request.httpMethod = method
    if let token = ProcessInfo.processInfo.environment["LA_CARTE_API_TOKEN"] {
      request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }
    if let body {
      request.httpBody = Data(body.utf8)
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    nonisolated(unsafe) var result: (Int, Data?) = (0, nil)
    let done = DispatchSemaphore(value: 0)
    URLSession.shared.dataTask(with: request) { data, response, _ in
      result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
      done.signal()
    }.resume()
    _ = done.wait(timeout: .now() + liveRequestTimeout)
    return result
  }

  private func liveJSON(_ url: String, method: String = "GET", body: String? = nil) throws -> Any {
    let data = try XCTUnwrap(liveRequest(url, method: method, body: body).1, "no response from \(url)")
    return try JSONSerialization.jsonObject(with: data)
  }

  private func liveStatus(_ url: String, method: String = "GET") -> Int { liveRequest(url, method: method).0 }

  @MainActor
  private func openDeck(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let button = el(app, "study.deck")
    XCTAssertTrue(button.waitFor(timeout: 10), "study.deck missing", file: file, line: line)
    button.tap()
    waitForDeckTitle(app, file: file, line: line)
  }

  @MainActor
  private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement { el(app, "deck.row.\(id.uppercased())") }

  @MainActor
  private func rowText(_ app: XCUIApplication, _ id: String, _ text: String) -> XCUIElement {
    row(app, id).staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
  }

  /// Note ids of the rows, top to bottom (sub-element ids like `.photo`, `.due` skipped).
  @MainActor
  private func rowIDs(_ app: XCUIApplication) -> [String] {
    guard let root = try? app.snapshot() else { return [] }
    var rows: [(String, CGFloat)] = []
    func walk(_ node: XCUIElementSnapshot) {
      let id = node.identifier
      if id.hasPrefix("deck.row."), id.dropFirst("deck.row.".count).count == 36, !node.frame.isEmpty,
         !rows.contains(where: { $0.0 == id }) {
        rows.append((id, node.frame.minY))
      }
      node.children.forEach(walk)
    }
    walk(root)
    return rows.sorted { $0.1 < $1.1 }.map { String($0.0.dropFirst("deck.row.".count)).uppercased() }
  }

  @MainActor
  private func waitUntil(_ what: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line,
                         _ condition: () -> Bool) {
    XCTAssertTrue(poll(timeout: timeout, condition), "timed out waiting for: \(what)", file: file, line: line)
  }

  /// Person row: name + description texts, `deck.row.<id>.photo` = a ~44 pt square labelled "Photo", left of the
  /// name and vertically centered in the row, and the state meta.
  @MainActor
  private func assertPersonRow(_ app: XCUIApplication, _ id: String, name: String, description: String, state: String,
                               file: StaticString = #filePath, line: UInt = #line) {
    waitUntil("row \(id) shows \(name)", file: file, line: line) { self.rowText(app, id, name).exists }
    XCTAssertTrue(rowText(app, id, description).exists, "row \(id) lacks '\(description)'", file: file, line: line)
    let photo = el(app, "deck.row.\(id).photo")
    XCTAssertTrue(photo.waitFor(timeout: 5), "deck.row.\(id).photo missing", file: file, line: line)
    waitForLabel(photo, "Photo", file: file, line: line)
    // 44 pt circle (+ stroke: the element measures 46 wide; its height varies with the row, checked on screenshots).
    XCTAssertEqual(photo.frame.width, 44, accuracy: 2.5, "thumbnail \(photo.frame)", file: file, line: line)
    let nameFrame = rowText(app, id, name).frame
    XCTAssertLessThan(photo.frame.maxX, nameFrame.minX, "thumbnail not left of the name", file: file, line: line)
    XCTAssertEqual(photo.frame.midY, row(app, id).frame.midY, accuracy: 3, "thumbnail not vertically centered",
                   file: file, line: line)
    waitForLabel(el(app, "deck.row.\(id).state"), state, file: file, line: line)
  }

  /// The direction row by its spec id; falls back to the id the build uses (`description-photo+name`, field order) so
  /// the rest of the flow still runs after the id mismatch is recorded.
  @MainActor
  private func dir(_ app: XCUIApplication, _ spec: String) -> XCUIElement {
    let element = el(app, "editor.direction.\(spec)")
    if element.exists || spec != "description-name+photo" { return element }
    return el(app, "editor.direction.description-photo+name")
  }

  @MainActor
  private func typeSegment(_ app: XCUIApplication, _ label: String) -> XCUIElement {
    let control = app.segmentedControls.matching(identifier: "editor.type").firstMatch
    return control.exists ? control.buttons[label] : el(app, "editor.type").buttons[label]
  }

  @MainActor
  private func type(_ app: XCUIApplication, _ id: String, _ text: String) {
    let field = el(app, id)
    scrollIntoView(app, field)
    field.tap()
    field.typeText(text)
  }

  @MainActor
  private func replace(_ app: XCUIApplication, _ id: String, with text: String) {
    let field = el(app, id)
    scrollIntoView(app, field)
    replaceText(field, with: text)
  }

  private func json(_ body: String) throws -> [String: Any] {
    try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any], "not JSON: \(body)")
  }

  private func prompts(_ body: [String: Any]) -> [[String]] {
    (body["directions"] as? [[String: Any]] ?? []).map { $0["prompt"] as? [String] ?? [] }
  }

  /// Each text is on screen inside the container `id`.
  @MainActor
  private func assertTexts(_ app: XCUIApplication, in id: String, _ texts: [String],
                           file: StaticString = #filePath, line: UInt = #line) {
    for text in texts {
      let t = app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
      XCTAssertTrue(t.waitFor(timeout: 5), "'\(text)' not on screen", file: file, line: line)
      XCTAssertTrue(el(app, id).frame.insetBy(dx: -1, dy: -1).contains(t.frame), "'\(text)' \(t.frame) not in \(id)",
                    file: file, line: line)
    }
  }

  /// None of `texts` anywhere in the accessibility tree (labels or values).
  @MainActor
  private func assertNoText(_ app: XCUIApplication, _ texts: [String], _ context: String,
                            file: StaticString = #filePath, line: UInt = #line) {
    for text in texts {
      let hit = app.descendants(matching: .any)
        .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch
      XCTAssertFalse(hit.exists, "'\(text)' on screen \(context)", file: file, line: line)
    }
  }

  /// The photo URL is never rendered as text.
  @MainActor
  private func assertNoURL(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let hit = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'http' OR label CONTAINS 'data:image'"))
      .firstMatch
    XCTAssertFalse(hit.exists, "URL shown as text: '\(hit.exists ? hit.label : "")'", file: file, line: line)
  }
}


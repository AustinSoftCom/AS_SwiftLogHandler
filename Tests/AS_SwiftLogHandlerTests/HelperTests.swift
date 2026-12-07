//  Copyright © 2026 Glenn L. Austin (AustinSoft.com)
//  Licensed under the MIT License. See LICENSE.txt for details.

@testable import AS_SwiftLogHandler
import Foundation
import Logging
import Testing

struct HelperTests {
	struct TestError: Error {}

	@Test
	func prepareMetadataMergesAllSources() throws {
		let base: Logger.Metadata = ["base": "b", "shared": "base"]
		let provider = Logger.MetadataProvider { ["provided": "p", "shared": "provider"] }

		// Nothing at all
		#expect(Helpers.prepareMetadata(base: [:], provider: nil, explicit: nil, error: nil) == nil)
		#expect(Helpers.prepareMetadata(base: [:], provider: nil, explicit: [:], error: nil) == nil)

		// Only the handler's metadata — must not be dropped
		#expect(Helpers.prepareMetadata(base: base, provider: nil, explicit: nil, error: nil) == base)

		// Provider overrides base, explicit overrides provider
		let merged = Helpers.prepareMetadata(base: base, provider: provider, explicit: ["shared": "explicit"], error: nil)
		#expect(merged == ["base": "b", "provided": "p", "shared": "explicit"])

		// Error adds its message and type
		let withError = try #require(Helpers.prepareMetadata(base: [:], provider: nil, explicit: nil, error: TestError()))
		#expect(withError["error.message"] != nil)
		#expect(withError["error.type"] == .string(String(reflecting: TestError.self)))
	}

	@Test
	func multipleFileOpening() async throws {
		let uuidString = UUID().uuidString
		let url = FileManager.default.temporaryDirectory.appending(path: uuidString).appendingPathExtension("log")
		let queue = DispatchSerialQueue(label: "testMultipleFileOpening")
		let fw1: FileWriter = try #require(Helpers.getWriter(url: url, fileHandling: .unbounded, queue: queue))
		let fw2: FileWriter = try #require(Helpers.getWriter(url: url, fileHandling: .unbounded, queue: queue))
		#expect(fw1 === fw2)
		#expect(await fw1.openCount == 2)
	}

	@Test
	func multipleSQLFileOpening() async throws {
		let uuidString = UUID().uuidString
		let url = FileManager.default.temporaryDirectory.appending(path: uuidString).appendingPathExtension("log")
		let queue = DispatchSerialQueue(label: "testMultipleFileOpening")
		let fw1: SQLiteFile = try #require(Helpers.getWriter(url: url, fileHandling: .unbounded, queue: queue))
		let fw2: SQLiteFile = try #require(Helpers.getWriter(url: url, fileHandling: .unbounded, queue: queue))
		#expect(fw1 === fw2)
		#expect(await fw1.openCount == 2)
	}

	/// Handlers sharing a writer must all use the writer's queue, not the one they were given,
	/// and copies made by `ensureUnique` must keep that queue — even after the writer is re-created.
	@Test
	func sharedWriterKeepsItsQueue() async throws {
		let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).appendingPathExtension("log")
		defer {
			Destination.File.ensureDeleted(url: url)
		}
		let queue1 = DispatchSerialQueue(label: "sharedWriterKeepsItsQueue1")
		let queue2 = DispatchSerialQueue(label: "sharedWriterKeepsItsQueue2")
		var handler1 = Destination.File(label: "one", url: url, queue: queue1)
		let handler2 = Destination.File(label: "two", url: url, queue: queue2)
		let writer = try #require(handler1.fileWriter)
		#expect(handler2.fileWriter === writer)
		#expect(await writer.executorQueue === queue1)

		// Would trap in `assumeIsolated` if handler2 used queue2.
		Logger(label: "two") { _ in handler2 }.info("shared writer")
		#expect(handler2.openCount == 2)

		// Close everything so the registry drops the writer, then force a copy to diverge,
		// which creates a brand new writer.
		handler2.close()
		let copy = handler1
		handler1.close()
		handler1.logLevel = .debug
		_ = copy
		let newWriter = try #require(handler1.fileWriter)
		#expect(newWriter !== writer)
		#expect(await newWriter.executorQueue === queue1)
		Logger(label: "one") { [handler1] _ in handler1 }.info("new writer")
		handler1.close()
	}
}

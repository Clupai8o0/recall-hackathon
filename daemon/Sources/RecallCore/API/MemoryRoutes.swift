// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Vapor

enum MemoryRoutes {
    static func register(on authed: any RoutesBuilder, service: any MemoryService) {
        let memory = authed.grouped("memory")

        memory.get("profile") { _ in
            try service.getProfile()
        }

        memory.get("facts") { _ -> [MemoryFactDTO] in
            try service.getFacts()
        }

        memory.get("context") { _ in
            try service.getContext()
        }

        memory.put("context") { req -> MemoryContextDTO in
            let payload = try req.content.decode(MemoryContextDTO.self)
            try service.setContext(payload.text)
            return payload
        }

        memory.post("rebuild") { _ async throws in
            try await service.rebuild()
        }
    }
}

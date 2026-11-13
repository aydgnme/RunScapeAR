//
//  StravaRepositoryError.swift
//  DataLayer
//
//  Created by Mert Ioan Aydogan on 15/10/2026.
//

public enum StravaRepositoryError: Error, Equatable, Sendable {
    case invalidRouteID
    case invalidActivityID
    /// The activity has no GPS stream (e.g. an indoor workout).
    case missingLocationData
}

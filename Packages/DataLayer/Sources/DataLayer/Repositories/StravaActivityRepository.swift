//
//  StravaActivityRepository.swift
//  DataLayer
//
//  Created by Mert Ioan Aydogan on 15/10/2026.
//

import Domain

public final class StravaActivityRepository:
    ActivityRepository,
    @unchecked Sendable
{
    /// Only the most recent activities are fetched to protect the Strava rate limit.
    static let maxActivityPages = 3
    static let activitiesPerPage = 30

    private let api: any StravaAPI

    private let activityMapper: StravaActivityMapper
    private let streamMapper: StravaActivityStreamMapper

    public convenience init(
        client: StravaClient
    ) {
        self.init(
            api: client,
            activityMapper: StravaActivityMapper(),
            streamMapper: StravaActivityStreamMapper()
        )
    }

    init(
        api: any StravaAPI,
        activityMapper: StravaActivityMapper = StravaActivityMapper(),
        streamMapper: StravaActivityStreamMapper = StravaActivityStreamMapper()
    ) {
        self.api = api
        self.activityMapper = activityMapper
        self.streamMapper = streamMapper
    }

    public func fetchActivities() async throws -> [ActivitySummary] {
        var summaries: [ActivitySummary] = []
        let perPage = Self.activitiesPerPage
        for page in 1 ... Self.maxActivityPages {
            try Task.checkCancellation()
            let batch = try await api.activities(
                page: page,
                perPage: perPage
            )
            summaries.append(contentsOf: batch.map {
                activityMapper.summary(from: $0)
            })
            if batch.count < perPage {
                break
            }
        }
        return summaries
    }

    public func fetchActivity(
        id: String
    ) async throws -> Activity {
        guard let activityID = Int64(id) else {
            throw StravaRepositoryError.invalidActivityID
        }

        async let activityRequest = api.activity(
            id: activityID
        )

        async let streamsRequest = api.activityStreams(
            id: activityID
        )

        let (activityDTO, streams) = try await (
            activityRequest,
            streamsRequest
        )

        let points: [ActivityPoint]
        do {
            points = try streamMapper.map(
                streams
            )
        } catch StravaActivityStreamMappingError.missingCoordinates {
            throw StravaRepositoryError.missingLocationData
        }

        return activityMapper.activity(
            from: activityDTO,
            points: points
        )
    }
}

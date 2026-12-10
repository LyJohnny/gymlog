//
//  BodyPathData.swift
//  MuscleMap
//
//  Created by Melih Colpan on 2026-02-09.
//  Copyright © 2026 Melih Colpan. All rights reserved.
//  Licensed under the MIT License.
//
//  Vendored into GymLog: trimmed to the male front/back bodies; `BodySlug` moved here from Muscle.swift
//  (without its `muscle` property). Everything else is unchanged.
//

import Foundation

/// SVG path data for a single body part, supporting common, left, and right sub-paths.
struct BodyPartPathData {
    let slug: BodySlug
    let common: [String]
    let left: [String]
    let right: [String]

    init(slug: BodySlug, common: [String] = [], left: [String] = [], right: [String] = []) {
        self.slug = slug
        self.common = common
        self.left = left
        self.right = right
    }

    /// All SVG path strings combined.
    var allPaths: [String] {
        common + left + right
    }
}

/// ViewBox configuration for body rendering.
struct BodyViewBox {
    let origin: CGPoint
    let size: CGSize

    var rect: CGRect {
        CGRect(origin: origin, size: size)
    }

    static let maleFront = BodyViewBox(
        origin: CGPoint(x: 0, y: 95),
        size: CGSize(width: 727, height: 1280)
    )

    static let maleBack = BodyViewBox(
        origin: CGPoint(x: 718, y: 95),
        size: CGSize(width: 727, height: 1280)
    )
}

/// Internal-only slug that includes hair for rendering purposes.
enum BodySlug: String, CaseIterable {
    case abs
    case biceps
    case calves
    case chest
    case deltoids
    case feet
    case forearm
    case gluteal
    case hamstring
    case hands
    case hair
    case head
    case knees
    case lowerBack = "lower-back"
    case obliques
    case quadriceps
    case tibialis
    case trapezius
    case triceps
    case upperBack = "upper-back"

    // New muscle groups
    case rotatorCuff = "rotator-cuff"
    case serratus
    case rhomboids

    // Sub-groups
    case ankles
    case adductors
    case neck
    case hipFlexors = "hip-flexors"
    case upperChest = "upper-chest"
    case lowerChest = "lower-chest"
    case innerQuad = "inner-quad"
    case outerQuad = "outer-quad"
    case upperAbs = "upper-abs"
    case lowerAbs = "lower-abs"
    case frontDeltoid = "front-deltoid"
    case rearDeltoid = "rear-deltoid"
    case upperTrapezius = "upper-trapezius"
    case lowerTrapezius = "lower-trapezius"
}

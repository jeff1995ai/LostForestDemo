//
//  ForestView.swift
//  LostForestDemo
//
//  Created by Jeff Gajewski on 9/8/25.
//
import SwiftUI
import SceneKit
import UIKit
import simd

struct ForestSceneView: UIViewRepresentable {
    // Meditation streak tracking
    @Binding var streakCount: Int
    @Binding var currentMessage: String?
    
    // Tunables
    let planeSize: CGFloat              // width & length of terrain in world units
    let heightAmplitude: Float          // taller hills -> larger value (e.g. 0.6–1.4)
    let gridSegments: Int               // mesh resolution (triangles ~ 2 * N^2)
    let useVertexHeightShading: Bool    // adds per-vertex gray gradient by height

    init(
        streakCount: Binding<Int>,
        currentMessage: Binding<String?>,
        planeSize: CGFloat = 6.0,
        heightAmplitude: Float = 0.8,
        gridSegments: Int = 96,
        useVertexHeightShading: Bool = true
    ) {
        self._streakCount = streakCount
        self._currentMessage = currentMessage
        self.planeSize = planeSize
        self.heightAmplitude = heightAmplitude
        self.gridSegments = max(2, gridSegments)
        self.useVertexHeightShading = useVertexHeightShading
    }

    // MARK: - UIViewRepresentable
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero, options: nil)
        let scene = SCNScene()
        view.scene = scene

        // Enhanced gradient background with deeper blue sky
        let topColor = UIColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0)        // Deep rich blue
        let bottomColor = UIColor(red: 0.95, green: 0.9, blue: 0.8, alpha: 1.0)    // Warm cream
        
        // Create gradient background
        let gradientImage = createGradientImage(topColor: topColor, bottomColor: bottomColor, size: CGSize(width: 100, height: 100))
        view.backgroundColor = bottomColor
        scene.background.contents = gradientImage

        view.autoenablesDefaultLighting = false // we add our own lights
        view.allowsCameraControl = true
        view.isPlaying = true
        view.preferredFramesPerSecond = 60
        view.rendersContinuously = false
        
        // Add tap gesture for planting trees
        let tapGesture = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        view.addGestureRecognizer(tapGesture)

        // Camera positioned for optimal hill visibility
        let cam = SCNCamera()
        cam.fieldOfView = 60
        let camNode = SCNNode()
        camNode.camera = cam
        camNode.position = SCNVector3(2, 5, 7)  // Slight angle to show relief better
        camNode.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(camNode)
        view.pointOfView = camNode

        // Enhanced lighting to show gentle terrain slopes through shadows
        let key = SCNLight()
        key.type = .directional
        key.intensity = 1000
        key.castsShadow = true
        key.shadowMode = .forward
        key.shadowSampleCount = 32
        key.shadowRadius = 4
        key.shadowColor = UIColor(white: 0, alpha: 0.6)  // Darker shadows for better contrast
        key.orthographicScale = planeSize * 1.6
        key.zNear = 0.1
        key.zFar = 50
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.eulerAngles = SCNVector3(-.pi * 0.25, .pi * 0.4, 0)  // Lower angle for longer shadows
        scene.rootNode.addChildNode(keyNode)

        let fill = SCNLight()
        fill.type = .directional
        fill.intensity = 300  // Reduced fill to maintain shadow contrast
        let fillNode = SCNNode()
        fillNode.light = fill
        fillNode.eulerAngles = SCNVector3(-.pi * 0.15, -.pi * 0.6, 0)
        scene.rootNode.addChildNode(fillNode)

        let amb = SCNLight()
        amb.type = .ambient
        amb.intensity = 80  // Lower ambient to preserve shadow definition
        let ambNode = SCNNode()
        ambNode.light = amb
        scene.rootNode.addChildNode(ambNode)
        
        
        // --- Simple multi-object terrain with clear height differences ---
        let terrainContainer = createSimpleTerrainObjects(coordinator: context.coordinator)
        scene.rootNode.addChildNode(terrainContainer)

        // --- Meditation streak system ---
        // Store references for streak updates
        context.coordinator.scene = scene
        context.coordinator.terrainContainer = terrainContainer
        context.coordinator.streakCountBinding = $streakCount
        
        // Initialize with current streak count
        updateStreakCount(streakCount, coordinator: context.coordinator)

        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        // Update when streakCount changes
        updateStreakCount(streakCount, coordinator: context.coordinator)
    }
    
    // MARK: - Public API for meditation streak tracking
    func updateStreakCount(_ count: Int, coordinator: Coordinator) {
        guard let scene = coordinator.scene,
              let terrainContainer = coordinator.terrainContainer else { return }
        
        let targetCount = min(max(count, 0), 14) // Clamp to 0-14
        
        // Add trees up to the target count
        while coordinator.treeNodes.count < targetCount {
            let index = coordinator.treeNodes.count
            let position = coordinator.treePositions[index]
            
            let tree = makeTreeNode()
            let groundHeight = groundY(in: terrainContainer, atX: position.x, z: position.y, coordinator: coordinator)
            
            // Animate tree dropping into place
            tree.position = SCNVector3(position.x, groundHeight + 5, position.y)
            scene.rootNode.addChildNode(tree)
            coordinator.treeNodes.append(tree)
            
            let dropAction = SCNAction.move(to: SCNVector3(position.x, groundHeight + 0.01, position.y), duration: 1.0)
            dropAction.timingMode = .easeInEaseOut
            tree.runAction(dropAction)
        }
        
        // Create light beam effect for new trees only (prevent duplicate effects)
        if coordinator.treeNodes.count == targetCount && 
           targetCount > 0 && 
           targetCount > coordinator.lastEffectShownForTreeCount {
            
            let lastTreeIndex = targetCount - 1
            let treePosition = coordinator.treePositions[lastTreeIndex]
            let groundHeight = groundY(in: terrainContainer, atX: treePosition.x, z: treePosition.y, coordinator: coordinator)
            
            // Update the tracker to prevent duplicate effects
            coordinator.lastEffectShownForTreeCount = targetCount
            
            // Create light beam after tree lands
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self.createLightBeam(at: SIMD3(treePosition.x, groundHeight, treePosition.y), in: scene)
                
                // Show encouraging message after light beam starts
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self.showEncouragingMessage(for: targetCount, coordinator: coordinator)
                }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    // MARK: - Coordinator (meditation streak tracking)  
    class Coordinator: NSObject {
        weak var scene: SCNScene?
        weak var terrainContainer: SCNNode?
        var streakCountBinding: Binding<Int>?
        var treeNodes: [SCNNode] = []
        var terrainHeightMap: [[Float]] = []
        var lastEffectShownForTreeCount: Int = 0  // Track which tree had effects shown last
        
        // Predetermined tree positions in a pleasing pattern
        let treePositions: [SIMD2<Float>] = [
            // Center area
            SIMD2(0, 0),
            // Inner ring
            SIMD2(-1.5, 1), SIMD2(1.5, 1), SIMD2(-1.5, -1), SIMD2(1.5, -1),
            // Outer ring
            SIMD2(-2.5, 0), SIMD2(2.5, 0), SIMD2(0, 2.5), SIMD2(0, -2.5),
            // Corner positions
            SIMD2(-2, 2), SIMD2(2, 2), SIMD2(-2, -2), SIMD2(2, -2),
            // Final positions
            SIMD2(-1, 2.5), SIMD2(1, -2.5)
        ]
        
        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let binding = streakCountBinding,
                  binding.wrappedValue < 14 else { return }
            
            // Increment tree count and update
            binding.wrappedValue += 1
        }
    }

    // MARK: - Tree placement (raycast against terrain objects)
    private func groundY(in terrainContainer: SCNNode, atX x: Float, z: Float, coordinator: Coordinator) -> Float {
        // Use the stored height map for exact terrain height
        let gridSize = 40
        let objectSize: Float = Float(planeSize) / Float(gridSize)
        let half = Float(planeSize) / 2.0
        
        // Convert world coordinates to grid coordinates
        let gridX = Int(((x + half) / objectSize).rounded())
        let gridZ = Int(((z + half) / objectSize).rounded())
        
        // Clamp to valid grid range
        let clampedX = max(0, min(gridSize - 1, gridX))
        let clampedZ = max(0, min(gridSize - 1, gridZ))
        
        // Return the exact height from the stored height map
        if !coordinator.terrainHeightMap.isEmpty {
            return coordinator.terrainHeightMap[clampedZ][clampedX]
        }
        
        return 0.0
    }

    private func makeTreeNode() -> SCNNode {
        // Create trunk
        let trunkRadius: CGFloat = 0.08
        let trunkHeight: CGFloat = 0.6
        let trunk = SCNCylinder(radius: trunkRadius, height: trunkHeight)
        let trunkMat = SCNMaterial()
        trunkMat.diffuse.contents = UIColor(red: 0.4, green: 0.25, blue: 0.15, alpha: 1.0) // Brown bark
        trunkMat.lightingModel = .phong
        trunkMat.roughness.contents = 0.9
        trunk.materials = [trunkMat]
        
        let trunkNode = SCNNode(geometry: trunk)
        trunkNode.position = SCNVector3(0, Float(trunkHeight / 2), 0)
        
        // Create foliage (cone)
        let cone = SCNCone(topRadius: 0, bottomRadius: 0.35, height: 1.2)
        let foliageMat = SCNMaterial()
        foliageMat.diffuse.contents = UIColor(red: 0.15, green: 0.4, blue: 0.2, alpha: 1.0) // Forest green
        foliageMat.lightingModel = .phong
        foliageMat.roughness.contents = 0.8
        cone.materials = [foliageMat]

        let foliageNode = SCNNode(geometry: cone)
        foliageNode.position = SCNVector3(0, Float(trunkHeight + 0.6), 0)
        
        // Combine trunk and foliage
        let treeNode = SCNNode()
        treeNode.addChildNode(trunkNode)
        treeNode.addChildNode(foliageNode)
        
        let s = Float(planeSize / 6.0) // keep trees proportional to plane
        treeNode.scale = SCNVector3(s, s, s)
        
        // Add slight random variation
        let variation = 0.8 + Float.random(in: 0.0...0.4) // 0.8 to 1.2 scale
        treeNode.scale = SCNVector3(s * variation, s * variation, s * variation)
        
        return treeNode
    }

    private func placeTree(_ node: SCNNode, in scene: SCNScene, atX x: Float, baseY targetBaseY: Float, z: Float) {
        // Tree should sit directly on the terrain surface 
        let epsilon: Float = 0.01

        node.position = SCNVector3(x, targetBaseY + 5, z) // start above terrain
        scene.rootNode.addChildNode(node)

        // Animate tree dropping to land exactly on the terrain surface
        let drop = SCNAction.move(to: SCNVector3(x, targetBaseY + epsilon, z), duration: 1.0)
        drop.timingMode = .easeInEaseOut
        node.runAction(drop)
    }

    
    // MARK: - Light Beam Effect for Tree Landing
    private func createLightBeam(at position: SIMD3<Float>, in scene: SCNScene) {
        // Create vertical beam geometry
        let beamHeight: Float = 8.0 // Extends into sky
        let beamRadius: Float = 0.15 // Relatively thin beam
        
        let beam = SCNCylinder(radius: CGFloat(beamRadius), height: CGFloat(beamHeight))
        
        // Light yellow glowing material
        let beamMaterial = SCNMaterial()
        beamMaterial.diffuse.contents = UIColor(red: 1.0, green: 1.0, blue: 0.7, alpha: 0.6) // Light yellow with transparency
        beamMaterial.emission.contents = UIColor(red: 1.0, green: 1.0, blue: 0.5, alpha: 0.8) // Bright glow
        beamMaterial.transparency = 0.6
        beamMaterial.blendMode = .add // Additive blending for glow effect
        beam.materials = [beamMaterial]
        
        let beamNode = SCNNode(geometry: beam)
        // Position beam so bottom is at ground level
        beamNode.position = SCNVector3(position.x, position.y + beamHeight / 2, position.z)
        
        scene.rootNode.addChildNode(beamNode)
        
        // Animate: Fade in quickly, stay briefly, then fade out
        beamNode.opacity = 0
        let fadeIn = SCNAction.fadeOpacity(to: 1.0, duration: 0.3)
        let wait = SCNAction.wait(duration: 1.0)  // Reduced from 2.0 to 1.0
        let fadeOut = SCNAction.fadeOut(duration: 0.7)  // Slightly faster fade
        let remove = SCNAction.removeFromParentNode()
        
        let sequence = SCNAction.sequence([fadeIn, wait, fadeOut, remove])
        beamNode.runAction(sequence)
    }
    
    // MARK: - Encouraging Message System
    private func showEncouragingMessage(for treeCount: Int, coordinator: Coordinator) {
        let message = getEncouragingMessage(for: treeCount)
        
        // Update UI through binding
        DispatchQueue.main.async {
            // Clear any existing message first
            self.currentMessage = nil
            
            // Set new message after brief delay to ensure clean transition
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                self.currentMessage = message
                
                // Clear message after 3 seconds
                DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                    // Only clear if this is still the current message
                    if self.currentMessage == message {
                        self.currentMessage = nil
                    }
                }
            }
        }
    }
    
    private func getEncouragingMessage(for treeCount: Int) -> String {
        // Sequential message list - messages appear in this exact order
        let sequentialMessages = [
            "Your faith journey begins",           // Tree 1
            "First steps toward peace",            // Tree 2  
            "A seed of hope is planted",           // Tree 3
            "Your dedication is growing",          // Tree 4
            "Steady progress in your walk",        // Tree 5
            "Building habits of the heart",        // Tree 6
            "Your spirit is strengthening",        // Tree 7
            "Finding rhythm in reflection",        // Tree 8
            "Roots growing deeper",                // Tree 9
            "Two weeks of faithful practice",      // Tree 10
            "Your forest of faith flourishes",     // Tree 11
            "Transformed by daily devotion",       // Tree 12
            "A testament to perseverance",         // Tree 13
            "Walking closely with purpose",        // Tree 14
            "Your commitment bears fruit"          // Tree 15+
        ]
        
        // Return message for this tree (1-indexed, so subtract 1)
        let messageIndex = treeCount - 1
        
        // For trees beyond our message list, cycle back to extended messages
        if messageIndex < sequentialMessages.count {
            return sequentialMessages[messageIndex]
        } else {
            // For trees 16+, cycle through the last few messages
            let extendedIndex = (messageIndex - 12) % 3 + 12  // Cycle through last 3 messages
            return sequentialMessages[extendedIndex]
        }
    }
    
    // MARK: - Improved organic terrain creation
    private func createSimpleTerrainObjects(coordinator: Coordinator) -> SCNNode {
        let container = SCNNode()
        
        let gridSize = 40  // 40x40 grid for ultra-smooth, seamless appearance
        let objectSize: Float = Float(planeSize) / Float(gridSize)
        let half = Float(planeSize) / 2.0
        
        // Generate height map for smooth transitions
        var heightMap = Array(repeating: Array(repeating: Float(0), count: gridSize), count: gridSize)
        
        // Create organic height variation with multiple layers
        for z in 0..<gridSize {
            for x in 0..<gridSize {
                let u = Float(x) / Float(gridSize)
                let v = Float(z) / Float(gridSize)
                
                // Combine multiple frequencies for organic hills
                let largeHills = 0.3 * sin(2.0 * 3.14159 * u) * sin(2.0 * 3.14159 * v)
                let mediumHills = 0.15 * sin(4.0 * 3.14159 * u + 1.5) * sin(4.0 * 3.14159 * v + 2.0)
                let smallVariations = 0.1 * Float.random(in: -1.0...1.0)
                
                let height = largeHills + mediumHills + smallVariations
                heightMap[z][x] = max(0.05, 0.2 + height) // Minimum height of 0.05
            }
        }
        
        // Smooth the height map for better transitions (extra smoothing for ultra-fine grid)
        heightMap = smoothHeightMap(heightMap, iterations: 4)
        
        // Store height map in coordinator for accurate tree placement
        coordinator.terrainHeightMap = heightMap
        
        // Create terrain objects with smoothed heights
        for z in 0..<gridSize {
            for x in 0..<gridSize {
                let worldX = -half + Float(x) * objectSize + objectSize / 2
                let worldZ = -half + Float(z) * objectSize + objectSize / 2
                let height = heightMap[z][x]
                
                // Create terrain object with generous chamfer for seamless blending
                let terrainObj = SCNBox(width: CGFloat(objectSize), 
                                      height: CGFloat(height), 
                                      length: CGFloat(objectSize), 
                                      chamferRadius: CGFloat(objectSize * 0.12)) // Larger chamfer for ultra-smooth blending
                
                // Color based on height for natural variation
                let normalizedHeight = (height - 0.05) / 0.6  // Normalize height range
                let t = min(max(normalizedHeight, 0.0), 1.0)
                
                let terrainMat = SCNMaterial()
                terrainMat.lightingModel = .phong
                terrainMat.roughness.contents = 0.85
                terrainMat.diffuse.contents = UIColor(
                    red: CGFloat(0.2 + t * 0.4),    // 0.2 to 0.6
                    green: CGFloat(0.3 + t * 0.4),  // 0.3 to 0.7  
                    blue: CGFloat(0.15 + t * 0.35), // 0.15 to 0.5
                    alpha: 1.0
                )
                terrainObj.materials = [terrainMat]
                
                let objNode = SCNNode(geometry: terrainObj)
                objNode.position = SCNVector3(worldX, height / 2, worldZ)
                container.addChildNode(objNode)
            }
        }
        
        // Add base slab underneath everything
        let slabThickness: CGFloat = 0.15
        let slab = SCNBox(width: planeSize, height: slabThickness, length: planeSize, chamferRadius: 0)
        let slabMat = SCNMaterial()
        slabMat.diffuse.contents = UIColor(white: 0.24, alpha: 1)
        slabMat.roughness.contents = 0.95
        slab.materials = [slabMat]
        
        let slabNode = SCNNode(geometry: slab)
        slabNode.position = SCNVector3(0, -Float(slabThickness / 2.0), 0)
        container.addChildNode(slabNode)
        
        return container
    }
    
    // Enhanced helper function for ultra-smooth height transitions with edge smoothing
    private func smoothHeightMap(_ heightMap: [[Float]], iterations: Int) -> [[Float]] {
        var smoothed = heightMap
        let gridSize = heightMap.count
        
        for iteration in 0..<iterations {
            var newMap = smoothed
            
            // Smooth interior tiles
            for z in 1..<gridSize-1 {
                for x in 1..<gridSize-1 {
                    let neighbors = [
                        smoothed[z-1][x], smoothed[z+1][x],
                        smoothed[z][x-1], smoothed[z][x+1],
                        smoothed[z-1][x-1], smoothed[z-1][x+1],
                        smoothed[z+1][x-1], smoothed[z+1][x+1]
                    ]
                    let average = neighbors.reduce(0, +) / Float(neighbors.count)
                    let blendFactor: Float = iteration < 2 ? 0.25 : 0.4
                    newMap[z][x] = (1.0 - blendFactor) * smoothed[z][x] + blendFactor * average
                }
            }
            
            // Smooth perimeter tiles for better edge transitions
            for z in 0..<gridSize {
                for x in 0..<gridSize {
                    if z == 0 || z == gridSize-1 || x == 0 || x == gridSize-1 {
                        // Gradually reduce height towards edges for smooth perimeter
                        let distanceFromEdge = min(min(x, gridSize-1-x), min(z, gridSize-1-z))
                        let edgeFactor = min(Float(distanceFromEdge) / 3.0, 1.0) // Gradual falloff
                        newMap[z][x] = max(0.05, newMap[z][x] * edgeFactor + 0.05)
                    }
                }
            }
            
            smoothed = newMap
        }
        return smoothed
    }

    // MARK: - Terrain building (CPU mesh from heightmap)
    /// Returns geometry + minY/maxY (used to seat the slab flush to valleys).
    private func buildTerrainGeometryFromHeightmap(
        imageName: String,
        size: Float,
        segments: Int,
        amplitude: Float,
        colorizeByHeight: Bool
    ) -> (SCNGeometry, Float, Float) {

        let heights = makeHeights(imageNamed: imageName, segments: segments)

        let vertsPerSide = segments + 1
        let vertCount = vertsPerSide * vertsPerSide

        var positions = [SIMD3<Float>](repeating: .zero, count: vertCount)
        var normals   = [SIMD3<Float>](repeating: .zero, count: vertCount)
        var colors    = [SIMD4<Float>](repeating: SIMD4(0.7, 0.7, 0.7, 1.0), count: vertCount)

        let half = size / 2
        let stepX = size / Float(segments)
        let stepZ = size / Float(segments)

        var minY: Float = .greatestFiniteMagnitude
        var maxY: Float = -.greatestFiniteMagnitude

        // Positions
        for z in 0...segments {
            for x in 0...segments {
                let idx = z * vertsPerSide + x
                let h01 = heights[z][x]                 // 0..1
                let y = (h01 - 0.5) * amplitude         // center around 0
                let px = -half + Float(x) * stepX
                let pz = -half + Float(z) * stepZ
                positions[idx] = SIMD3(px, y, pz)
                minY = min(minY, y)
                maxY = max(maxY, y)
                
            }
        }

        // Normals via central differences
        func h(_ zi: Int, _ xi: Int) -> Float { heights[zi.clamped(0, segments)][xi.clamped(0, segments)] }
        for z in 0...segments {
            for x in 0...segments {
                let dhdx = ((h(z, x+1) - h(z, x-1)) * amplitude) / (2 * stepX)
                let dhdz = ((h(z+1, x) - h(z-1, x)) * amplitude) / (2 * stepZ)
                var n = SIMD3<Float>(-dhdx, 1.0, -dhdz)
                n = simd_normalize(n)
                normals[z * vertsPerSide + x] = n
            }
        }

        // Enhanced vertex coloring for clear hill visibility
        if colorizeByHeight {
            let span = max(maxY - minY, 0.0001)
            for z in 0...segments {
                for x in 0...segments {
                    let idx = z * vertsPerSide + x
                    let y = positions[idx].y
                    var t = (y - minY) / span           // 0..1
                    t = pow(t, 0.7)                     // Gamma for better contrast
                    
                    // More pronounced color variation for visibility
                    let valleyColor = SIMD3<Float>(0.25, 0.35, 0.2)   // Darker valleys
                    let hillColor = SIMD3<Float>(0.6, 0.7, 0.5)       // Lighter hills
                    
                    let finalColor = valleyColor + t * (hillColor - valleyColor)
                    
                    colors[idx] = SIMD4(finalColor.x, finalColor.y, finalColor.z, 1.0)
                }
            }
        }

        // Indices (two tris per quad)
        var indices = [UInt32]()
        indices.reserveCapacity(segments * segments * 6)
        for z in 0..<segments {
            for x in 0..<segments {
                let i0 = UInt32(z * vertsPerSide + x)
                let i1 = UInt32(z * vertsPerSide + x + 1)
                let i2 = UInt32((z + 1) * vertsPerSide + x)
                let i3 = UInt32((z + 1) * vertsPerSide + x + 1)
                indices.append(contentsOf: [i0, i1, i2,  i2, i1, i3])
            }
        }

        // Convert to SCN geometry
        let posData = Data(bytes: positions, count: positions.count * MemoryLayout<SIMD3<Float>>.stride)
        let nrmData = Data(bytes: normals,   count: normals.count   * MemoryLayout<SIMD3<Float>>.stride)
        let idxData = Data(bytes: indices,   count: indices.count   * MemoryLayout<UInt32>.stride)

        let posSrc = SCNGeometrySource(
            data: posData, semantic: .vertex, vectorCount: vertCount,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride
        )
        let nrmSrc = SCNGeometrySource(
            data: nrmData, semantic: .normal, vectorCount: vertCount,
            usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: MemoryLayout<Float>.size,
            dataOffset: 0, dataStride: MemoryLayout<SIMD3<Float>>.stride
        )

        var sources: [SCNGeometrySource] = [posSrc, nrmSrc]

        if useVertexHeightShading {
            let colData = Data(bytes: colors, count: colors.count * MemoryLayout<SIMD4<Float>>.stride)
            let colSrc = SCNGeometrySource(
                data: colData, semantic: .color, vectorCount: vertCount,
                usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: MemoryLayout<Float>.size,
                dataOffset: 0, dataStride: MemoryLayout<SIMD4<Float>>.stride
            )
            sources.append(colSrc)
        }

        let elem = SCNGeometryElement(
            data: idxData, primitiveType: .triangles,
            primitiveCount: indices.count / 3, bytesPerIndex: MemoryLayout<UInt32>.size
        )

        let geom = SCNGeometry(sources: sources, elements: [elem])
        return (geom, minY, maxY)
    }

    private func makeHeights(imageNamed name: String, segments: Int) -> [[Float]] {
        guard let img = UIImage(named: name)?.cgImage else {
            return proceduralHeights(segments: segments)
        }

        let width = img.width
        let height = img.height
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        let bitsPerComponent = 8

        var raw = [UInt8](repeating: 0, count: Int(bytesPerRow * height))
        guard let ctx = CGContext(
            data: &raw, width: width, height: height,
            bitsPerComponent: bitsPerComponent, bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return proceduralHeights(segments: segments)
        }

        ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))

        let vertsPerSide = segments + 1
        var H = Array(repeating: Array(repeating: Float(0), count: vertsPerSide), count: vertsPerSide)

        for z in 0...segments {
            for x in 0...segments {
                let u = Float(x) / Float(segments)
                let v = Float(z) / Float(segments)
                let px = Int((u * Float(width  - 1)).rounded())
                let py = Int((v * Float(height - 1)).rounded())
                let idx = (py * width + px) * bytesPerPixel
                let r = Float(raw[idx + 0]), g = Float(raw[idx + 1]), b = Float(raw[idx + 2])
                let gray = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
                H[z][x] = Float(gray) // 0..1
            }
        }
        return H
    }

    private func proceduralHeights(segments: Int) -> [[Float]] {
        let vertsPerSide = segments + 1
        var H = Array(repeating: Array(repeating: Float(0.5), count: vertsPerSide), count: vertsPerSide)
        for z in 0...segments {
            for x in 0...segments {
                let u = Float(x) / Float(segments)
                let v = Float(z) / Float(segments)
                
                // Simple, gentle sine wave pattern for meditation-appropriate hills
                // Reduced frequency for larger, gentler hills
                let h = 0.5 + 0.5 * sin(3.14159 * u) * sin(3.14159 * v)
                H[z][x] = h.clamped01()
            }
        }
        return H
    }
    
    private func createGradientImage(topColor: UIColor, bottomColor: UIColor, size: CGSize) -> UIImage? {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [topColor.cgColor, bottomColor.cgColor]
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: [0.0, 1.0])
            
            context.cgContext.drawLinearGradient(
                gradient!,
                start: CGPoint(x: 0, y: 0),
                end: CGPoint(x: 0, y: size.height),
                options: []
            )
        }
    }
}

// MARK: - Small helpers
fileprivate extension Comparable {
    func clamped(_ a: Self, _ b: Self) -> Self { min(max(self, a), b) }
}
fileprivate extension Float {
    func clamped01() -> Float { self.clamped(0, 1) }
}
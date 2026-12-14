/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import BinaryCodable
import LogViewKit
import SymmetryKit
import SimulationKit
import RenderKit
import MathKit
import simd

// An Movie is a list of Movie's. It is a set of actors that each contain a list of frames for that actor
public final class Scene: NSObject, ObjectViewer, BinaryDecodable, BinaryEncodable, NSPasteboardWriting, NSPasteboardReading
{
  // a Scene has a surface for the whole scene
  // all movies in the scene add to the scene potential energy surface
  private static var classVersionNumber: Int = 1
  public var displayName : String = ""
  public var movies: [Movie] = []
  
  public var filteredAndSortedObjects: [Movie] = [Movie]()
  
  public weak var selectedMovie: Movie? = nil
  public var selectedMovies: Set< Movie > = Set()
  
  public var filterPredicate: (Movie) -> Bool = {_ in return true}
  var sortDescriptors: [NSSortDescriptor] = []
  
  public var frames: [iRASPAObject]
  {
    return self.movies.flatMap{$0.frames}
  }
  
  public var totalNumberOfAtoms: Int
  {
    return self.movies.map{$0.totalNumberOfAtoms}.reduce(0,+)
  }
  
  // MARK: -
  // MARK: StructureViewer protocol implementation
  
  public var allIRASPObjects: [iRASPAObject]
  {
    return self.movies.flatMap{$0.allIRASPObjects}
  }
  
  public var selectedRenderFrames: [RKRenderObject]
  {
    return self.movies.flatMap{$0.selectedRenderFrames}
  }
  
  public var allRenderFrames: [RKRenderObject]
  {
    return self.movies.flatMap{$0.allRenderFrames}
  }
  
  public override init()
  {
    movies = []
  }
  
  public init(scene: Scene)
  {
    self.displayName = scene.displayName
    self.movies = scene.movies
  }
  
  public convenience init(movies: [Movie])
  {
    self.init()
    self.movies = movies
  }
  
  public convenience init(frames: [iRASPAObject])
  {
    self.init()
    self.movies = [Movie(frames: frames)]
  }
  
  public convenience init(name: String, movies: [Movie])
  {
    self.init()
    self.displayName = name
    self.movies = movies
  }
  
  public convenience init(parser: [[SKStructure]])
  {
    self.init()
    
    let defaultForceField: SKForceFieldSet = SKForceFieldSet()
    let defaultColorSet: SKColorSet = SKColorSet(colorScheme: SKColorSets.ColorScheme.jmol)
    // Warm up shared read-only singletons before any concurrent frame construction.
    _ = PredefinedElements.sharedInstance
    
    for movies in parser
    {
      let movie: Movie = Movie()
      movie.displayName = movies.first?.displayName ?? "new"
      self.displayName = movie.displayName
      
      let frameCount: Int = movies.count
      if frameCount >= 4
      {
        var builtFrames: [iRASPAObject?] = Array(repeating: nil, count: frameCount)
        var overrideNames: [String?] = Array(repeating: nil, count: frameCount)
        builtFrames.withUnsafeMutableBufferPointer
        { framesBuf in
          overrideNames.withUnsafeMutableBufferPointer
          { namesBuf in
            DispatchQueue.concurrentPerform(iterations: frameCount)
            { frameIndex in
              let result = Scene.buildImportedFrame(movies[frameIndex],
                                                    frameIndex: frameIndex,
                                                    totalFramesInMovie: frameCount,
                                                    defaultForceField: defaultForceField,
                                                    defaultColorSet: defaultColorSet)
              framesBuf[frameIndex] = result.object
              namesBuf[frameIndex] = result.overrideMovieName
            }
          }
        }
        movie.frames.reserveCapacity(frameCount)
        for frameIndex in 0..<frameCount
        {
          if let overrideName: String = overrideNames[frameIndex]
          {
            movie.displayName = overrideName
          }
          if let obj: iRASPAObject = builtFrames[frameIndex]
          {
            movie.frames.append(obj)
          }
        }
      }
      else
      {
        for (frameIndex, frame) in movies.enumerated()
        {
          let result = Scene.buildImportedFrame(frame,
                                                frameIndex: frameIndex,
                                                totalFramesInMovie: frameCount,
                                                defaultForceField: defaultForceField,
                                                defaultColorSet: defaultColorSet)
          if let overrideName: String = result.overrideMovieName
          {
            movie.displayName = overrideName
          }
          movie.frames.append(result.object)
        }
      }
      self.movies.append(movie)
    }
  }

  private static func buildImportedFrame(_ frame: SKStructure,
                                         frameIndex: Int,
                                         totalFramesInMovie: Int,
                                         defaultForceField: SKForceFieldSet,
                                         defaultColorSet: SKColorSet) -> (object: iRASPAObject, overrideMovieName: String?)
  {
    let spaceGroupHallNumber: Int = frame.spaceGroupHallNumber ?? 1
    let spaceGroup: SKSpacegroup = SKSpacegroup(HallNumber: spaceGroupHallNumber, cifSymmetryOperations: frame.cifSymmetryOperations)
    
    let atoms: [SKAsymmetricAtom] = frame.atoms
    let cell: SKCell = frame.cell ?? SKCell(a: 20.0, b: 20.0, c: 20.0, alpha: 90.0*Double.pi/180.0, beta: 90.0*Double.pi/180.0, gamma: 90.0*Double.pi/180.0)
    
    // create the appropriate type of structure
    let displayName: String = frame.displayName ?? "new"
    var overrideMovieName: String? = nil
    let iRASPAstructure: iRASPAObject
    var expectsFractionalCoordinates: Bool? = nil
    switch(frame.kind)
    {
    case .molecule:
      let molecule: Structure = Structure.molecule(name: displayName)
      molecule.cell = cell
      molecule.drawUnitCell = false
      iRASPAstructure = iRASPAObject(structure: molecule)
      expectsFractionalCoordinates = false
    case .protein:
      let protein: Structure = Structure.protein(name: displayName)
      protein.cell = cell
      protein.drawUnitCell = false
      iRASPAstructure = iRASPAObject(structure: protein)
      expectsFractionalCoordinates = false
    case .dna:
      let dna: Structure = Structure.dna(name: displayName)
      dna.cell = cell
      dna.drawUnitCell = false
      iRASPAstructure = iRASPAObject(structure: dna)
      expectsFractionalCoordinates = false
    case .crystal:
      let crystal: Structure = Structure.crystal(name: displayName)
      crystal.cell = cell
      crystal.drawUnitCell = true
      crystal.spaceGroup = spaceGroup
      iRASPAstructure = iRASPAObject(structure: crystal)
      expectsFractionalCoordinates = true
    case .molecularCrystal:
      let molecularCrystal: Structure = Structure.molecularCrystal(name: displayName)
      molecularCrystal.cell = cell
      molecularCrystal.spaceGroup = spaceGroup
      molecularCrystal.drawUnitCell = true
      iRASPAstructure = iRASPAObject(structure: molecularCrystal)
      expectsFractionalCoordinates = false
    case .proteinCrystal:
      let proteinCrystal: Structure = Structure.proteinCrystal(name: displayName)
      proteinCrystal.cell = cell
      proteinCrystal.spaceGroup = spaceGroup
      proteinCrystal.drawUnitCell = true
      iRASPAstructure = iRASPAObject(structure: proteinCrystal)
      expectsFractionalCoordinates = false
    case .dnaCrystal:
      let dnaCrystal: Structure = Structure.dnaCrystal(name: displayName)
      dnaCrystal.cell = cell
      dnaCrystal.spaceGroup = spaceGroup
      dnaCrystal.drawUnitCell = true
      iRASPAstructure = iRASPAObject(structure: dnaCrystal)
      expectsFractionalCoordinates = false
    case .proteinCrystalSolvent:
      let proteinCrystal: Structure = Structure.proteinCrystal(name: "SOLVENT")
      overrideMovieName = "SOLVENT"
      proteinCrystal.cell = cell
      proteinCrystal.spaceGroup = spaceGroup
      proteinCrystal.drawUnitCell = true
      iRASPAstructure = iRASPAObject(structure: proteinCrystal)
      expectsFractionalCoordinates = false
    case .crystalSolvent, .structure:
      iRASPAstructure = iRASPAObject(structure: Structure(name: displayName))
    case .RASPADensityVolume:
      let RASPADensityVolume: VolumetricData = VolumetricData(name: displayName, dimensions: frame.dimensions, spacing: frame.spacing, cell: cell, data: frame.gridData, dataType: frame.dataType, sourceKind: .RASPAVolumetricData)
      iRASPAstructure = iRASPAObject(volumetricData: RASPADensityVolume)
    case .VTKDensityVolume:
      let VTKDensityVolume: VolumetricData = VolumetricData(name: displayName, dimensions: frame.dimensions, spacing: frame.spacing, cell: cell, data: frame.gridData, dataType: frame.dataType, sourceKind: .VTKVolumetricData)
      iRASPAstructure = iRASPAObject(volumetricData: VTKDensityVolume)
    case .VASPDensityVolume:
      let VASPDensityVolume: Structure = Structure.vaspVolumetric(name: displayName, dimensions: frame.dimensions, spacing: frame.spacing, cell: cell, data: frame.gridData, range: frame.range, average: frame.average, variance: frame.variance, VASPType: frame.VASPType)
      VASPDensityVolume.drawUnitCell = true
      iRASPAstructure = iRASPAObject(structure: VASPDensityVolume)
      expectsFractionalCoordinates = true
    case .GaussianCubeVolume:
      let GaussianCubeVolume: Structure = Structure.gaussianCubeVolumetric(name: displayName, dimensions: frame.dimensions, spacing: frame.spacing, cell: cell, data: frame.gridData, range: frame.range, average: frame.average, variance: frame.variance)
      GaussianCubeVolume.drawUnitCell = true
      iRASPAstructure = iRASPAObject(structure: GaussianCubeVolume)
      expectsFractionalCoordinates = true
    default:
      LogQueue.shared.warning(destination: nil, message: "\(displayName): unrecognized structure kind \(frame.kind); importing as generic structure")
      iRASPAstructure = iRASPAObject(structure: Structure(name: displayName))
    }
    
    if let wantsFractional: Bool = expectsFractionalCoordinates
    {
      for i in 0..<atoms.count
      {
        if wantsFractional && !atoms[i].fractional
        {
          atoms[i].fractional = true
          atoms[i].position = cell.inverseFullCell * atoms[i].position
        }
        else if !wantsFractional && atoms[i].fractional
        {
          atoms[i].fractional = false
          atoms[i].position = cell.fullCell * atoms[i].position
        }
      }
    }
    
    for unknownAtom in frame.unknownAtoms
    {
      LogQueue.shared.warning(destination: nil, message: "\(displayName): unknown chemical element of atom-name \(unknownAtom)")
    }
    
    let elementSet: [SKElement] = PredefinedElements.sharedInstance.elementSet
    let structureRef: Structure? = iRASPAstructure.object as? Structure
    var structureAtoms: [SKAsymmetricAtom] = []
    structureAtoms.reserveCapacity(atoms.count)
    for atom in atoms
    {
      let atomicNumber: Int = atom.elementIdentifier
      let elementString: String = elementSet[atomicNumber].chemicalSymbol
      let color: NSColor = defaultColorSet[elementString] ?? NSColor.black
      let drawRadius: Double = structureRef?.drawRadius(elementId: atomicNumber) ?? 1.0
      let bondDistanceCriteria: Double = defaultForceField[elementString]?.userDefinedRadius ?? 1.0
      
      let structureAtom: SKAsymmetricAtom = SKAsymmetricAtom(modelAtom: atom, color: color, drawRadius: drawRadius, bondDistanceCriteria: bondDistanceCriteria)
      structureAtoms.append(structureAtom)
    }
    
    let useProteinHierarchy: Bool = iRASPAstructure.object.proteinRibbonEditor != nil
    let useDnaHierarchy: Bool = iRASPAstructure.object.dnaRibbonEditor != nil
    let atomTreeNodes: [SKAtomTreeNode]
    if useProteinHierarchy
    {
      atomTreeNodes = ProteinAtomTreeBuilder.build(from: structureAtoms)
    }
    else if useDnaHierarchy
    {
      atomTreeNodes = DNAAtomTreeBuilder.build(from: structureAtoms)
    }
    else
    {
      atomTreeNodes = structureAtoms.map{SKAtomTreeNode(representedObject: $0)}
    }
    
    if let atomViewer = iRASPAstructure.object as? AtomViewer
    {
      atomViewer.atomTreeController.rootNodes = atomTreeNodes
    }
    
    rebuildImportedRibbonBackbone(iRASPAstructure.object)
    
    if let structureViewer = iRASPAstructure.object as? Structure
    {
      structureViewer.expandSymmetry()
      
      if let drawUnitCell: Bool = frame.drawUnitCell
      {
        structureViewer.drawUnitCell = drawUnitCell
      }
      
      if let numberOfChannels: Int = frame.numberOfChannels
      {
        structureViewer.structureNumberOfChannelSystems = numberOfChannels
      }
      
      if let numberOfPockets: Int = frame.numberOfPockets
      {
        structureViewer.structureNumberOfInaccessiblePockets = numberOfPockets
      }
      
      if let dimensionality: Int = frame.dimensionality
      {
        structureViewer.structureDimensionalityOfPoreSystem = dimensionality
      }
      
      if let Di: Double = frame.Di
      {
        structureViewer.structureLargestCavityDiameter = Di
      }
      
      if let Df: Double = frame.Df
      {
        structureViewer.structureRestrictingPoreLimitingDiameter = Df
      }
      
      if let Dif: Double = frame.Dif
      {
        structureViewer.structureLargestCavityDiameterAlongAViablePath = Dif
      }
      
      if frame.materialType == .unspecified
      {
        frame.applyInferredMaterialType()
      }
      structureViewer.structureMaterialType = frame.materialType.displayName
      structureViewer.setRepresentationStyle(style: .default)
      
      let forceFieldName: String = SKForceFieldSets.suggestedDisplayName(for: frame.materialType)
      let forceFieldSet: SKForceFieldSet = SKForceFieldSet.predefined(named: forceFieldName)
      structureViewer.setRepresentationForceField(forceField: forceFieldName, forceFieldSet: forceFieldSet)
      structureViewer.setRepresentationColorScheme(colorSet: defaultColorSet)
    }
    
    let deferRibbonMesh: Bool = (totalFramesInMovie > 1 && frameIndex > 0)
    let isLargeMovie: Bool = (totalFramesInMovie >= 20)
    applyImportedRibbonDefaults(iRASPAstructure.object, deferMeshBuild: deferRibbonMesh, isLargeMovie: isLargeMovie)
    
    // Refine the material type using the expanded periodic bond graph (for non-protein/non-DNA structures),
    // then reuse the same computed bonds both for building blocks and for the bondSetController.
    var precomputedBonds: [SKBondNode]? = nil
    let needsMaterialRefinement: Bool = (frame.kind != .protein && frame.kind != .proteinCrystal && frame.kind != .dna && frame.kind != .dnaCrystal)
    if needsMaterialRefinement,
       let structure: Structure = iRASPAstructure.object as? Structure,
       let coordinates: SKBuildingBlockAssigner.Coordinates = structure.buildingBlockCoordinates
    {
      structure.atomTreeController.tag()
      let importedBonds: [SKBondNode] = structure.computeBonds()
      precomputedBonds = importedBonds

      var names: [String] = frame.materialTypeNameHints
      if let displayName: String = frame.displayName, !displayName.isEmpty
      {
        names.append(displayName)
      }
      let asymmetricAtoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map{$0.representedObject}
      let refined: SKStructure.MaterialType = SKStructure.MaterialType.infer(
        from: asymmetricAtoms,
        cell: structure.cell,
        bonds: importedBonds,
        coordinates: coordinates,
        kind: structure.periodic ? .crystal : frame.kind,
        names: names)
      if refined != .unspecified && refined != frame.materialType
      {
        let previousForceField: String = SKForceFieldSets.suggestedDisplayName(for: frame.materialType)
        frame.materialType = refined
        structure.structureMaterialType = refined.displayName
        let updatedForceField: String = SKForceFieldSets.suggestedDisplayName(for: refined)
        if updatedForceField != previousForceField
        {
          let updatedForceFieldSet: SKForceFieldSet = SKForceFieldSet.predefined(named: updatedForceField)
          structure.setRepresentationForceField(forceField: updatedForceField, forceFieldSet: updatedForceFieldSet)
          precomputedBonds = nil
        }
      }

      if structure.chemicalMaterialType == .polymer,
         structure.proteinRibbon == nil,
         structure.dnaRibbon == nil,
         structure.polymerRibbon == nil
      {
        attachImportedPolymerRibbonIfApplicable(structure, deferMeshBuild: deferRibbonMesh, isLargeMovie: isLargeMovie)
      }

      if structure.canAssignBuildingBlocks,
         !structure.atomTreeController.rootNodes.contains(where: {$0.isGroup})
      {
        SKBuildingBlockAssigner.assignBuildingBlocks(in: structure.atomTreeController, bonds: importedBonds, materialType: structure.chemicalMaterialType, coordinates: coordinates)
      }
    }
    
    if let structure: Structure = iRASPAstructure.object as? Structure,
       structure.chemicalMaterialType == .polymer,
       structure.proteinRibbon == nil,
       structure.dnaRibbon == nil,
       structure.polymerRibbon == nil
    {
      attachImportedPolymerRibbonIfApplicable(structure, deferMeshBuild: deferRibbonMesh, isLargeMovie: isLargeMovie)
    }
    
    // compute the bounding-box of the atoms
    iRASPAstructure.object.reComputeBoundingBox()
    
    if let atomViewer = iRASPAstructure.object as? AtomViewer
    {
      atomViewer.atomTreeController.tag()
    }
    
    if let bondViewer = iRASPAstructure.object as? BondViewer,
       let structure: Structure = iRASPAstructure.object as? Structure,
       structure.drawBonds
    {
      if let reusedBonds: [SKBondNode] = precomputedBonds
      {
        bondViewer.bondSetController.bonds = reusedBonds
        bondViewer.bondSetController.tag()
      }
      else
      {
        bondViewer.bondSetController.tag()
        bondViewer.reComputeBonds()
      }
    }
    
    if let structuralPropertyViewer = iRASPAstructure.object as? StructuralPropertyViewer
    {
      structuralPropertyViewer.recomputeDensityProperties()
    }
    
    return (object: iRASPAstructure, overrideMovieName: overrideMovieName)
  }
  
  public var allObjects: [Object]
  {
    return self.movies.flatMap{$0.allObjects}
  }
  
  public func setToCoreMOFStyle(structure: Structure)
  {
    structure.atomRepresentationStyle = .fancy
    
    structure.structureMaterialType = "MOF"
    structure.setRepresentationStyle(style: .fancy)
    
    let calender = NSCalendar.current
    var dateComponents: DateComponents = DateComponents()
    dateComponents.year = 2014
    dateComponents.month = 10
    dateComponents.day = 4
    let date: Date = calender.date(from: dateComponents)!

    structure.authorFirstName = "Yongchul"
    structure.authorMiddleName = " "
    structure.authorLastName = "Chung"
    structure.authorOrchidID = ""
    structure.authorResearcherID = ""
    structure.authorAffiliationUniversityName = "Northwestern University"
    structure.authorAffiliationFacultyName = ""
    structure.authorAffiliationInstituteName = "Department of Chemical and Biological Engineering"
    structure.authorAffiliationCityName = "Evanston"
    structure.authorAffiliationCountryName = Locale.current.localizedString(forRegionCode: "US") ?? "Netherlands"
    structure.creationDate = date
    structure.creationTemperature = ""
    structure.creationTemperatureScale = .Kelvin
    structure.creationPressure = ""
    structure.creationPressureScale = .Pascal
    structure.creationMethod = .simulation
    structure.creationUnitCellRelaxationMethod = .allFixed
    structure.creationAtomicPositionsSoftwarePackage = "Materials Studio"
    structure.creationAtomicPositionsIonsRelaxationAlgorithm = .none
    structure.creationAtomicPositionsIonsRelaxationCheck = .none
    structure.creationAtomicPositionsForcefield = ""
    structure.creationAtomicPositionsForcefieldDetails = ""
    structure.creationAtomicChargesSoftwarePackage = ""
    structure.creationAtomicChargesAlgorithms = ""
    structure.creationAtomicChargesForcefield = ""
    structure.creationAtomicChargesForcefieldDetails = ""
    structure.citationArticleTitle = "Computation-Ready, Experimental Metal-Organic Frameworks: A Tool to Enable High-Throughput Computation of Nanoporous Crystals"
    structure.citationJournalTitle = "Chemistry of Materials"
    structure.citationAuthors = "Y.G. Chung, J. Camp, M. Haranczyk, B.J. Sikora, W. Bury, V. Krungleviciute, T. Yildirim, O.K. Farha, D.S.   and R.Q. Snurr"
    structure.citationJournalVolume = "26"
    structure.citationJournalNumber = "21"
    structure.citationJournalPageNumbers = "6185-6192"
    structure.citationDOI = "10.1021/cm502594j"
    structure.citationPublicationDate = date
    structure.citationDatebaseCodes = ""
  }
  
  public func setToCoreMOF2019Style(structure: Structure)
  {
    structure.atomRepresentationStyle = .fancy
    
    structure.structureMaterialType = "MOF"
    structure.setRepresentationStyle(style: .fancy)
    
    let calender = NSCalendar.current
    var dateComponents: DateComponents = DateComponents()
    dateComponents.year = 2019
    dateComponents.month = 11
    dateComponents.day = 4
    let date: Date = calender.date(from: dateComponents)!

    structure.authorFirstName = "Yongchul"
    structure.authorMiddleName = " "
    structure.authorLastName = "Chung"
    structure.authorOrchidID = ""
    structure.authorResearcherID = ""
    structure.authorAffiliationUniversityName = "Pusan National University"
    structure.authorAffiliationFacultyName = ""
    structure.authorAffiliationInstituteName = "School of Chemical and Biomolecular Engineering"
    structure.authorAffiliationCityName = "Busan"
    structure.authorAffiliationCountryName = Locale.current.localizedString(forRegionCode: "KR") ?? "Netherlands"
    structure.creationDate = date
    structure.creationTemperature = ""
    structure.creationTemperatureScale = .Kelvin
    structure.creationPressure = ""
    structure.creationPressureScale = .Pascal
    structure.creationMethod = .simulation
    structure.creationUnitCellRelaxationMethod = .allFixed
    structure.creationAtomicPositionsSoftwarePackage = "Materials Studio"
    structure.creationAtomicPositionsIonsRelaxationAlgorithm = .none
    structure.creationAtomicPositionsIonsRelaxationCheck = .none
    structure.creationAtomicPositionsForcefield = ""
    structure.creationAtomicPositionsForcefieldDetails = ""
    structure.creationAtomicChargesSoftwarePackage = ""
    structure.creationAtomicChargesAlgorithms = ""
    structure.creationAtomicChargesForcefield = ""
    structure.creationAtomicChargesForcefieldDetails = ""
    structure.citationArticleTitle = "Advances, Updates, and Analytics for the Computation-Ready, Experimental Metal–Organic Framework Database: CoRE MOF 2019"
    structure.citationJournalTitle = "Chemistry of Materials"
    structure.citationAuthors = "Yongchul G. Chung, Emmanuel Haldoupis, Benjamin J. Bucior, Maciej Haranczyk, Seulchan Lee, Hongda Zhang, Konstantinos D. Vogiatzis, Marija Milisavljevic, Sanliang Ling, Jeffrey S. Camp, Ben Slater, J. Ilja Siepmann*, David S. Sholl, and Randall Q. Snurr"
    structure.citationJournalVolume = "64"
    structure.citationJournalNumber = "12"
    structure.citationJournalPageNumbers = "5985-5998"
    structure.citationDOI = "10.1021/acs.jced.9b00835"
    structure.citationPublicationDate = date
    structure.citationDatebaseCodes = ""
  }
  
  public func setToDDECStyle(structure: Structure)
  {
    structure.atomRepresentationStyle = .fancy
    structure.structureMaterialType = "MOF"
    structure.setRepresentationStyle(style: .fancy)
    
    let calender = NSCalendar.current
    var dateComponents: DateComponents = DateComponents()
    dateComponents.year = 2016
    dateComponents.month = 1
    dateComponents.day = 7
    let date: Date = calender.date(from: dateComponents)!

    structure.authorFirstName = "Dalar"
    structure.authorMiddleName = " "
    structure.authorLastName = "Nazarian"
    structure.authorOrchidID = ""
    structure.authorResearcherID = ""
    structure.authorAffiliationUniversityName = "Georgia Institute of Technology"
    structure.authorAffiliationFacultyName = ""
    structure.authorAffiliationInstituteName = "School of Chemical & Biomolecular Engineering"
    structure.authorAffiliationCityName = "Atlanta"
    structure.authorAffiliationCountryName = Locale.current.localizedString(forRegionCode: "US") ?? "Netherlands"
    structure.creationDate = date
    structure.creationTemperature = ""
    structure.creationTemperatureScale = .Kelvin
    structure.creationPressure = ""
    structure.creationPressureScale = .Pascal
    structure.creationMethod = .simulation
    structure.creationUnitCellRelaxationMethod = .allFixed
    structure.creationAtomicPositionsSoftwarePackage = "Materials Studio"
    structure.creationAtomicPositionsIonsRelaxationAlgorithm = .none
    structure.creationAtomicPositionsIonsRelaxationCheck = .none
    structure.creationAtomicPositionsForcefield = ""
    structure.creationAtomicPositionsForcefieldDetails = ""
    structure.creationAtomicChargesSoftwarePackage = "VASP 5.3.5"
    structure.creationAtomicChargesAlgorithms = "DDEC"
    structure.creationAtomicChargesForcefield = ""
    structure.creationAtomicChargesForcefieldDetails = ""
    structure.citationArticleTitle = "A Comprehensive Set of High-Quality Point Charges for Simulations of Metal-Organic Frameworks"
    structure.citationJournalTitle = "Chemistry of Materials"
    structure.citationAuthors = "D. Nazarian, J. Camp, and D.S. Sholl"
    structure.citationJournalVolume = "28"
    structure.citationJournalNumber = "3"
    structure.citationJournalPageNumbers = "785-793"
    structure.citationDOI = "10.1021/acs.chemmater.5b03836"
    structure.citationPublicationDate = date
    structure.citationDatebaseCodes = ""
  }
  
  private func setToIZAStyle(structure: Structure)
  {
    structure.atomRepresentationStyle = .default
    structure.structureMaterialType = "Zeolite"
    structure.setRepresentationStyle(style: .default)
    
    structure.drawAdsorptionSurface = true
    structure.adsorptionSurfaceFrontSideDiffuseColor = NSColor.init(colorCode: 0xFFFF66)
    structure.adsorptionSurfaceBackSideDiffuseColor = NSColor.init(colorCode: 0x80FF00)
    
    let calender = NSCalendar.current
    var dateComponents: DateComponents = DateComponents()
    dateComponents.year = 2017
    dateComponents.month = 3
    dateComponents.day = 17
    let date: Date = calender.date(from: dateComponents)!

    var dateComponents2: DateComponents = DateComponents()
    dateComponents2.year = 2007
    dateComponents2.month = 2
    dateComponents2.day = 1
    let date2: Date = calender.date(from: dateComponents2)!

    structure.authorFirstName = "Christian"
    structure.authorMiddleName = " "
    structure.authorLastName = "Baerlocher"
    structure.authorOrchidID = ""
    structure.authorResearcherID = ""
    structure.authorAffiliationUniversityName = "ETH Zürich"
    structure.authorAffiliationFacultyName = ""
    structure.authorAffiliationInstituteName = "Laboratorium f. Kristallographie"
    structure.authorAffiliationCityName = "Zürich"
    structure.authorAffiliationCountryName = Locale.current.localizedString(forRegionCode: "CH") ?? "Netherlands"
    structure.creationDate = date
    structure.creationTemperature = ""
    structure.creationTemperatureScale = .Kelvin
    structure.creationPressure = ""
    structure.creationPressureScale = .Pascal
    structure.creationMethod = .simulation
    structure.creationUnitCellRelaxationMethod = .unknown
    structure.creationAtomicPositionsSoftwarePackage = "DLS76"
    structure.creationAtomicPositionsIonsRelaxationAlgorithm = .none
    structure.creationAtomicPositionsIonsRelaxationCheck = .none
    structure.creationAtomicPositionsForcefield = ""
    structure.creationAtomicPositionsForcefieldDetails = ""
    structure.creationAtomicChargesSoftwarePackage = ""
    structure.creationAtomicChargesAlgorithms = ""
    structure.creationAtomicChargesForcefield = ""
    structure.creationAtomicChargesForcefieldDetails = ""
    structure.citationArticleTitle = "Atlas of Zeolite Framework Types"
    structure.citationJournalTitle = "Elsevier"
    structure.citationAuthors = "Christian Baerlocher, Lynne B. McCusker and David H. Olson "
    structure.citationJournalVolume = ""
    structure.citationJournalNumber = ""
    structure.citationJournalPageNumbers = ""
    structure.citationDOI = "978-0-444-53064-6"
    structure.citationPublicationDate = date2
    structure.citationDatebaseCodes = ""
  }
  
  public override var description: String
  {
    return "Scene (\(super.description)), arranged movie-objects: \(self.movies)"
  }
  
  // MARK: -
  // MARK: NSPasteboardWriting support
  
  // 1) an object added to the pasteboard will first be sent an 'writableTypesForPasteboard' message
  // 2) the object will then receive an 'pasteboardPropertyListForType' for each of these types
  
  
  public func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    return [NSPasteboard.PasteboardType(NSPasteboardTypeStructure)]
  }
  
  
  public func writingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.WritingOptions
  {
    return NSPasteboard.WritingOptions.promised
  }
  
  public func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any?
  {
    let binaryEncoder: BinaryEncoder = BinaryEncoder()
    binaryEncoder.encode(self)
    return Data(binaryEncoder.data)
  }
  
  
  // MARK: -
  // MARK: NSPasteboardReading support
  
  // 1) the pasteboard will try to find a class that can read pasteboard data, sending it an 'readableTypesForPasteboard' message
  // 2) once such a class had been found, it will sent the class an 'init' message
  
  public class func readingOptions(forType type: NSPasteboard.PasteboardType, pasteboard: NSPasteboard) -> NSPasteboard.ReadingOptions
  {
    return NSPasteboard.ReadingOptions()
  }
  
  public class func readableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType]
  {
    return [NSPasteboard.PasteboardType(NSPasteboardTypeStructure)]
  }
  
  public convenience required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType)
  {
    guard let data: Data = propertyList as? Data,
          let scene: Scene = try? BinaryDecoder(data: [UInt8](data)).decode(Scene.self) else
    {
      return nil
    }
    self.init(scene: scene)
  }
  
  public static func ==(lhs: Scene, rhs: Scene) -> Bool
  {
    return lhs === rhs
  }
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(Scene.classVersionNumber)
    encoder.encode(self.displayName)
    encoder.encode(self.movies)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > Scene.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    self.displayName = try decoder.decode(String.self)
    self.movies  = try decoder.decode([Movie].self)
  }
}

fileprivate func rebuildImportedProteinBackbone(_ object: Object)
{
  object.proteinRibbonEditor?.rebuildBackboneStructure()
}

fileprivate func rebuildImportedRibbonBackbone(_ object: Object)
{
  object.dnaRibbonEditor?.rebuildBackboneStructure()
  object.proteinRibbonEditor?.rebuildBackboneStructure()
}

fileprivate func applyImportedStructureRibbonSelectionDefaults(_ structure: Structure)
{
  structure.atomSelectionStyle = .WorleyNoise3D
  structure.bondSelectionStyle = .WorleyNoise3D
}

fileprivate func hideAtomsBehindImportedRibbon(_ object: Object, residueCount: Int)
{
  // Hide leaf atoms behind the imported ribbon while keeping group containers enabled.
  guard residueCount > 0,
        let atomViewer: AtomViewer = object as? AtomViewer else {return}
  for node in atomViewer.atomTreeController.flattenedLeafNodes()
  {
    node.representedObject.isVisible = false
  }
}

/// Imported proteins open as a ribbon with licorice atoms (hidden behind the ribbon) and Default
/// ribbon lighting.
fileprivate func applyImportedProteinRibbonDefaults(_ object: Object, deferMeshBuild: Bool = false, isLargeMovie: Bool = false)
{
  guard let structure: Structure = object as? Structure,
        let proteinRibbon: ProteinRibbonComponent = structure.proteinRibbon else {return}
  
  // Solvent-only protein crystals have no backbone to sweep; keeping atoms avoids an empty view.
  if structure.containsOnlySolventAtoms()
  {
    return
  }
  
  structure.setRepresentationStyle(style: .licorice)
  // Thinner than stock licorice 0.25: with a ribbon drawn, thick sticks bury the backbone.
  structure.setBondScaleFactor(0.1)
  structure.drawUnitCell = false
  applyImportedStructureRibbonSelectionDefaults(structure)
  
  proteinRibbon.drawRibbon = true
  // Licorice leaves drawAtoms/drawBonds on so any atom can be brought back over the ribbon.
  structure.drawAtoms = true
  structure.drawBonds = true
  
  let atomCount: Int = structure.atomTreeController.flattenedLeafNodes().count
  let residueCount: Int = proteinRibbon.backbone.alphaCarbonResidueCount
  
  if let ribbonEditor: ProteinRibbonStructureEditor = structure.proteinRibbonEditor
  {
    var params: ProteinRibbonMeshParameters = ProteinRibbonMeshParameters.forImportedStructure(atomCount: atomCount, residueCount: residueCount)
    if isLargeMovie
    {
      params.subdivisionsPerSegment = min(params.subdivisionsPerSegment, 12)
      params.crossSectionRingResolution = min(params.crossSectionRingResolution, 16)
    }
    ribbonEditor.ribbonMeshParameters = params
    ribbonEditor.applyRibbonRepresentationStyle(.default)
  }
  
  hideAtomsBehindImportedRibbon(structure, residueCount: residueCount)
  if deferMeshBuild
  {
    proteinRibbon.deferRibbonMeshBuild()
  }
  else
  {
    structure.rebuildBackbone()
  }
}

fileprivate func applyImportedDNARibbonDefaults(_ object: Object, deferMeshBuild: Bool = false, isLargeMovie: Bool = false)
{
  guard let structure: Structure = object as? Structure,
        let dnaRibbon: DNARibbonComponent = structure.dnaRibbon else {return}
  
  if structure.containsOnlySolventAtoms()
  {
    return
  }
  
  structure.setRepresentationStyle(style: .licorice)
  structure.setBondScaleFactor(0.1)
  structure.drawUnitCell = false
  applyImportedStructureRibbonSelectionDefaults(structure)
  
  dnaRibbon.drawRibbon = true
  structure.drawAtoms = true
  structure.drawBonds = true
  
  let atomCount: Int = structure.atomTreeController.flattenedLeafNodes().count
  let nucleotideCount: Int = dnaRibbon.backbone.nucleotideResidueCount
  let sizingCount: Int = nucleotideCount > 0 ? nucleotideCount : atomCount
  
  if let ribbonEditor: DNARibbonStructureEditor = structure.dnaRibbonEditor
  {
    var params: ProteinRibbonMeshParameters = ProteinRibbonMeshParameters.forImportedStructure(atomCount: atomCount, residueCount: sizingCount)
    if isLargeMovie
    {
      params.subdivisionsPerSegment = min(params.subdivisionsPerSegment, 12)
      params.crossSectionRingResolution = min(params.crossSectionRingResolution, 16)
    }
    ribbonEditor.dnaRibbonMeshParameters = params
    ribbonEditor.applyRibbonRepresentationStyle(.default)
    ribbonEditor.ribbonColorSet = .ndbStandard
    ribbonEditor.ribbonScaleFactor = 1.0
    ribbonEditor.nucleicAcidBackboneStyle = .oval
    ribbonEditor.nucleicAcidTraceMode = .phosphateMode4
    ribbonEditor.nucleicAcidBaseStyle = .slabs
    ribbonEditor.nucleicAcidShow3PrimeArrow = true
    ribbonEditor.nucleicAcidOvalLength = 1.35
    ribbonEditor.nucleicAcidOvalWidth = 0.25
    ribbonEditor.nucleicAcidRingWidth = 0.1
    ribbonEditor.nucleicAcidLadderRadius = 0.15
  }
  
  hideAtomsBehindImportedRibbon(structure, residueCount: nucleotideCount)
  if deferMeshBuild
  {
    dnaRibbon.deferRibbonMeshBuild()
  }
  else
  {
    structure.rebuildBackbone()
  }
}

fileprivate func applyImportedPolymerRibbonDefaults(_ object: Object, deferMeshBuild: Bool = false, isLargeMovie: Bool = false)
{
  guard let structure: Structure = object as? Structure,
        let polymerRibbon: PolymerRibbonComponent = structure.polymerRibbon else {return}
  
  if structure.containsOnlySolventAtoms()
  {
    return
  }
  
  structure.setRepresentationStyle(style: .licorice)
  structure.setBondScaleFactor(0.1)
  if !structure.periodic
  {
    structure.drawUnitCell = false
  }
  applyImportedStructureRibbonSelectionDefaults(structure)
  
  polymerRibbon.drawRibbon = true
  structure.drawAtoms = true
  structure.drawBonds = true
  
  if let ribbonEditor: PolymerRibbonStructureEditor = structure.polymerRibbonEditor
  {
    ribbonEditor.applyRibbonRepresentationStyle(.default)
    ribbonEditor.ribbonScaleFactor = 1.0
    ribbonEditor.polymerRibbonStyle = .tubeAndRings
    ribbonEditor.polymerColorScheme = .byChain
    if isLargeMovie
    {
      ribbonEditor.ribbonSubdivisionsPerSegment = min(ribbonEditor.ribbonSubdivisionsPerSegment, 6)
      ribbonEditor.ribbonCrossSectionRingResolution = min(ribbonEditor.ribbonCrossSectionRingResolution, 12)
    }
  }
  
  if deferMeshBuild
  {
    polymerRibbon.rebuildBackboneStructure()
    hideAtomsBehindImportedRibbon(structure, residueCount: polymerRibbon.backbone.nodeCount)
    polymerRibbon.deferRibbonMeshBuild()
  }
  else
  {
    polymerRibbon.rebuildBackbone(from: structure)
    hideAtomsBehindImportedRibbon(structure, residueCount: polymerRibbon.backbone.nodeCount)
  }
}

fileprivate func attachImportedPolymerRibbonIfApplicable(_ structure: Structure, deferMeshBuild: Bool = false, isLargeMovie: Bool = false)
{
  guard !structure.containsOnlySolventAtoms() else { return }
  let atoms: [SKAsymmetricAtom] = structure.atomTreeController.flattenedLeafNodes().map { $0.representedObject }
  let isPeriodic: Bool = structure.periodicDomain != nil
  let isFractional: Bool = structure.periodicDomain?.isFractional ?? false
  let probeBackbone: PolymerBackbone = PolymerBackbone.build(from: atoms,
                                                             cell: structure.cell,
                                                             isPeriodic: isPeriodic,
                                                             isFractional: isFractional)
  guard !probeBackbone.chains.isEmpty else { return }
  PolymerAtomTreeBuilder.applyHierarchyIfNeeded(to: structure.atomTreeController,
                                                cell: structure.cell,
                                                isPeriodic: isPeriodic,
                                                isFractional: isFractional)
  structure.polymerRibbon = PolymerRibbonComponent()
  applyImportedPolymerRibbonDefaults(structure, deferMeshBuild: deferMeshBuild, isLargeMovie: isLargeMovie)
}

fileprivate func applyImportedRibbonDefaults(_ object: Object, deferMeshBuild: Bool = false, isLargeMovie: Bool = false)
{
  if object.dnaRibbonEditor != nil
  {
    applyImportedDNARibbonDefaults(object, deferMeshBuild: deferMeshBuild, isLargeMovie: isLargeMovie)
  }
  else if object.proteinRibbonEditor != nil
  {
    applyImportedProteinRibbonDefaults(object, deferMeshBuild: deferMeshBuild, isLargeMovie: isLargeMovie)
  }
  else if object.polymerRibbonEditor != nil
  {
    applyImportedPolymerRibbonDefaults(object, deferMeshBuild: deferMeshBuild, isLargeMovie: isLargeMovie)
  }
}










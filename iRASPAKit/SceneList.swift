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
import RenderKit
import SimulationKit
import MathKit
import simd


// A scene contains a list of Movies: FKArrayController<Scene>
public final class SceneList:  ObjectViewer, BinaryDecodable, BinaryEncodable
{  
  private static var classVersionNumber: Int = 1
  public var displayName : String = ""
  public var scenes: [Scene] = []
  
  public var filteredAndSortedObjects: [Scene] = [Scene]()
  
  public weak var selectedScene: Scene? = nil
  
  public var filterPredicate: (Scene) -> Bool = {_ in return true}
  var sortDescriptors: [NSSortDescriptor] = []
  
  public var frames: [iRASPAObject]
  {
    return self.scenes.flatMap{$0.movies}.flatMap{$0.frames}
  }
  
  public var totalNumberOfAtoms: Int
  {
    return self.scenes.map{$0.totalNumberOfAtoms}.reduce(0,+)
  }
  
  // MARK: -
  // MARK: StructureViewer protocol implementation
  
  /// Returns all the structures in the sceneList
  public var allIRASPObjects: [iRASPAObject]
  {
    return self.scenes.flatMap{$0.allIRASPObjects}
  }
  
  public var selectedRenderFrames: [RKRenderObject]
  {
    return self.scenes.flatMap{$0.selectedRenderFrames}
  }

  public var allRenderFrames: [RKRenderObject]
  {
    return self.scenes.flatMap{$0.allRenderFrames}
  }
  
  public init()
  {
    scenes = []
  }
  
  public convenience init(name: String, scenes: [Scene])
  {
    self.init()
    self.displayName = name
    self.scenes = scenes
  }
  
  public convenience init(scenes: [Scene])
  {
    self.init()
    self.scenes = scenes
  }
  
  public convenience init(frames: [iRASPAObject])
  {
    self.init()
    self.scenes = [Scene(frames: frames)]
  }
  
  public var allObjects: [Object]
  {
    return self.scenes.flatMap{$0.allObjects}
  }
  
  public var allAdsorptionSurfaceStructures: [SKRenderAdsorptionSurfaceStructure]
  {
    // FIX
    return self.scenes.flatMap{$0.movies.flatMap{$0.allObjects.compactMap({$0 as? Structure}).map{$0 as SKRenderAdsorptionSurfaceStructure}}}
  }
  
  public var selectedFrames: [Movie : Set<iRASPAObject>]
  {
    get
    {
      var selection: [Movie : Set<iRASPAObject>] = [:]
      
      for movie in self.scenes.flatMap({$0.movies})
      {
        selection[movie] = movie.selectedFrames
      }
      
      return selection
    }
    set(newValue)
    {
      self.scenes.flatMap{$0.movies}.forEach({$0.selectedFrames = []})
      for (movie, selection) in newValue
      {
        movie.selectedFrames = selection
      }
    }
  }
  
  // used to store the selection in undo/redo
  public var selectedMovies: [Scene: Set<Movie>]
  {
    get
    {
      var selection: [Scene : Set<Movie>] = [:]
      
      for scene in self.scenes
      {
        selection[scene] = scene.selectedMovies
      }
      
      return selection
    }
    set(newValue)
    {
      self.scenes.forEach({$0.selectedMovies = []})
      for (scene, selection) in newValue
      {
        scene.selectedMovies = selection
      }
    }
  }
  
  public var selection: (selectedScene: Scene?, selectedMovie: [Scene : Movie?], selectedFrame: [Movie : iRASPAObject?], selectedMovies: [Scene : Set<Movie>], selectedFrames: [Movie : Set<iRASPAObject>])
  {
    get
    {
      let movies: [Movie] = self.scenes.flatMap{$0.movies}
      let savedSelectedScene: Scene? = self.selectedScene
      
      let savedSelectedMovie: [Scene : Movie?] = self.scenes.reduce(into: [Scene : Movie?]()) {$0[$1] = $1.selectedMovie}
      let savedSelectedFrame: [Movie : iRASPAObject?] = movies.reduce(into: [Movie : iRASPAObject?]()) {$0[$1] = $1.selectedFrame}
    
      let savedSelectedMovies: [Scene : Set<Movie>]  = self.scenes.reduce(into: [Scene : Set<Movie>]()) {$0[$1] = $1.selectedMovies}
      let savedSelectedFrames: [Movie : Set<iRASPAObject>] = movies.reduce(into: [Movie : Set<iRASPAObject>]()) {$0[$1] = $1.selectedFrames}
      
      return (selectedScene: savedSelectedScene, selectedMovie: savedSelectedMovie, selectedFrame: savedSelectedFrame, selectedMovies: savedSelectedMovies, selectedFrames: savedSelectedFrames)
    }
    set(newValue)
    {
      self.selectedScene = newValue.selectedScene
      
      self.scenes.forEach{$0.selectedMovie = nil; $0.selectedMovies = []}
      self.scenes.flatMap{$0.movies}.forEach{$0.selectedFrame = nil; $0.selectedFrames = []}
      
      newValue.selectedMovie.forEach{$0.selectedMovie = $1}
      newValue.selectedFrame.forEach{$0.selectedFrame = $1}
      
      newValue.selectedMovies.forEach{$0.selectedMovies = $1}
      newValue.selectedFrames.forEach{$0.selectedFrames = $1}
    }
  }
  
  var selectionIndexPaths: [IndexPath]
  {
    get
    {
      var indexPaths: [IndexPath] = []
      for (sceneIndex, scene) in scenes.enumerated()
      {
        for (movieIndex, movie) in scene.movies.enumerated()
        {
          for (frameIndex, frame) in movie.frames.enumerated()
          {
            if movie.selectedFrames.contains(frame)
            {
              let indexPath: IndexPath = IndexPath(indexes: [sceneIndex,movieIndex, frameIndex])
              indexPaths.append(indexPath)
            }
          }
        }
      }
      return indexPaths
    }
    set(indexPaths)
    {
      self.selectedScene = nil
      for scene in self.scenes
      {
        scene.selectedMovie = nil
        scene.selectedMovies = []
        for movie in scene.movies
        {
          movie.selectedFrame = nil
          movie.selectedFrames = []
        }
      }
      for indexPath in indexPaths
      {
        guard indexPath.count >= 3 else { continue }
        let sceneIndex: Int = indexPath[0]
        let movieIndex: Int = indexPath[1]
        let frameIndex: Int = indexPath[2]
        guard sceneIndex >= 0 && sceneIndex < scenes.count else { continue }
        let scene: Scene = scenes[sceneIndex]
        guard movieIndex >= 0 && movieIndex < scene.movies.count else { continue }
        let movie: Movie = scene.movies[movieIndex]
        guard frameIndex >= 0 && frameIndex < movie.frames.count else { continue }
        let frame: iRASPAObject = movie.frames[frameIndex]
        movie.selectedFrames.insert(frame)
        if movie.selectedFrame == nil { movie.selectedFrame = frame }
        scene.selectedMovies.insert(movie)
        if scene.selectedMovie == nil { scene.selectedMovie = movie }
        if self.selectedScene == nil { self.selectedScene = scene }
      }
    }
  }
  
  
  // used in movie-playing
  public func setAllMovieFramesToBeginning()
  {
    for scene in self.scenes
    {
      scene.movies.forEach { (movie) in
        movie.selectedFrame = movie.frames.first
        if let selectedFrame = movie.selectedFrame
        {
          movie.selectedFrames = [selectedFrame]
        }
        else
        {
          movie.selectedFrames = []
        }
      }
    }
  }
  
  // used in movie-playing
  public func setAllMovieFramesToEnd()
  {
    for scene in self.scenes
    {
      scene.movies.forEach { (movie) in
        movie.selectedFrame = movie.frames.last
        if let selectedFrame = movie.selectedFrame
        {
          movie.selectedFrames = [selectedFrame]
        }
        else
        {
          movie.selectedFrames = []
        }
      }
    }
  }
  
  public func advanceAllMovieFrames()
  {
    for scene in self.scenes
    {
      for movie in scene.movies
      {
        if let selectedFrame = movie.selectedFrame,
           let selectedIndex = movie.frames.firstIndex(of: selectedFrame),
           selectedIndex + 1 < movie.frames.count
        {
          let advancedSelectedFrame = movie.frames[selectedIndex + 1]
          movie.selectedFrame = advancedSelectedFrame
          movie.selectedFrames = [advancedSelectedFrame]
        }
      }
      
    }
  }
  
  public func synchronizeAllMovieFrames(to selectedFrameIndex: Int)
  {
    for scene in self.scenes
    {
      for movie in scene.movies
      {
        if !movie.frames.isEmpty
        {
          let frame = movie.frames[min(max(0, selectedFrameIndex), movie.frames.count-1)]
          movie.selectedFrame = frame
          movie.selectedFrames = [frame]
        }
        else
        {
          movie.selectedFrame = nil
          movie.selectedFrames = []
        }
      }
    }
  }
  
  // used in 'makeMovie' (RenderTabViewController)
  public var maximumNumberOfFrames: Int?
  {
    return (self.scenes.flatMap{$0.movies.map{$0.frames.count}}).max()
  }

  /// Total frame count across all movies in this scene list (0 if empty).
  public var totalMovieFrameCount: Int
  {
    return maximumNumberOfFrames ?? 0
  }

  /// Current 0-based frame index of the active movie (falling back to the first multi-frame movie).
  public var currentMovieFrameIndex: Int
  {
    if let movie: Movie = self.selectedScene?.selectedMovie,
       let frame: iRASPAObject = movie.selectedFrame,
       let index: Int = movie.frames.firstIndex(of: frame)
    {
      return index
    }
    for scene in self.scenes
    {
      for movie in scene.movies where movie.frames.count > 1
      {
        if let frame: iRASPAObject = movie.selectedFrame,
           let index: Int = movie.frames.firstIndex(of: frame)
        {
          return index
        }
      }
    }
    return 0
  }
  
  
  public func indexPath(_ movie: Movie) -> IndexPath?
  {
    let count: Int = self.scenes.count
    for i: Int in 0..<count
    {
      if let index: Int = scenes[i].movies.firstIndex(of: movie)
      {
        return [i,index]
      }
    }
    return nil
  }
  
  
  public func rowForSectionTuple(_ sceneIndex: Int, movieIndex: Int) -> Int
  {
    guard sceneIndex >= 0 && sceneIndex < self.scenes.count else { return 0 }
    var count: Int = 0
    
    for i in 0..<sceneIndex
    {
      count += self.scenes[i].movies.count
    }
    count += max(0, movieIndex)
    return count
  }
  
  public static func ==(lhs: SceneList, rhs: SceneList) -> Bool
  {
    return lhs === rhs
  }
  
  // MARK: -
  // MARK: Binary Encodable support
  
  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(SceneList.classVersionNumber)
    encoder.encode(self.displayName)
    encoder.encode(self.scenes)
  }
  
  public required init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > SceneList.classVersionNumber
    {
      throw BinaryDecodableError.invalidArchiveVersion
    }
    
    self.displayName = try decoder.decode(String.self)
    self.scenes = try decoder.decode([Scene].self)
  }
  
}









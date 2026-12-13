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
import CloudKit
import SimulationKit

public struct DocumentData: BinaryDecodable, BinaryEncodable
{
  private static var classVersionNumber: Int = 1
  public var projectData: ProjectTreeController
  
  
  // create the "GALLERY", "PROJECTS", "ICLOUD PUBLIC" root-nodes  
  public var projectRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[1]
  }
  
  public var projectLocalRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[1].childNodes[0]
  }
  
  public var galleryRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[0]
  }
  
  public var galleryLocalRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[0].childNodes[0]
  }
  
  public var cloudRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[2]
  }
  
  public var cloudCoREMOFRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[2].childNodes[0].childNodes[0]
  }
  
  public var cloudCoREMOFDDECRootNode: ProjectTreeNode
  {
    return projectData.rootNodes[2].childNodes[0].childNodes[1]
  }
  
  public var cloudCoREMOFASR2019RootNode: ProjectTreeNode
  {
    return projectData.rootNodes[2].childNodes[0].childNodes[2]
  }
  
  public var cloudCoREMOFFSR2019RootNode: ProjectTreeNode
  {
    return projectData.rootNodes[2].childNodes[0].childNodes[3]
  }
  
  public var cloudIZARootNode: ProjectTreeNode
  {
    return projectData.rootNodes[2].childNodes[0].childNodes[4]
  }
  
  public init()
  {
    projectData = ProjectTreeController()
    
    if projectData.rootNodes.count > 1 && !projectData.rootNodes[1].childNodes.isEmpty
    {
      projectLocalRootNode.isExpanded = true
      projectLocalRootNode.isEditable = false
    }
  }

  // MARK: -
  // MARK: Binary Encodable support

  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encoder.encode(DocumentData.classVersionNumber)
    encoder.encode(self.projectData)
    encoder.encode(Int(0x6f6b6179))
  }

  // MARK: -
  // MARK: Binary Decodable support
  
  public init(fromBinary decoder: BinaryDecoder) throws
  {
    let versionNumber: Int = try decoder.decode(Int.self)
    if versionNumber > DocumentData.classVersionNumber
    {
      throw iRASPAError.invalidArchiveVersion
    }
    
    projectData = try decoder.decode(ProjectTreeController.self)
    let magicNumber = try decoder.decode(Int.self)
    if magicNumber != Int(0x6f6b6179)
    {
      throw BinaryDecodableError.invalidMagicNumber
    }
  }

}

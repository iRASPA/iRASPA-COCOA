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

// MARK: - Binary Encodable & Decodable Support

extension ProjectTreeNode
{
  private func encodeHeaderAndThumbnail(to encoder: BinaryEncoder, encodeRepresentedObject: Bool?)
  {
    encoder.encode(ProjectTreeNode.classVersionNumber)
    encoder.encode(self.displayName)
    encoder.encode(self.isEditable)
    encoder.encode(self.isDropEnabled)

    if let encodeRepresentedObject = encodeRepresentedObject
    {
      encoder.encode(self.representedObject, encodeRepresentedObject: encodeRepresentedObject)
    }
    else
    {
      encoder.encode(self.representedObject)
    }

    encoder.encode(thumbnail ?? Data())
  }

  private static func decodeThumbnail(from decoder: BinaryDecoder, version: Int) throws -> Data?
  {
    guard version >= 2 else { return nil }
    let dataLength: UInt32 = try decoder.decode(UInt32.self)
    guard dataLength != UInt32(0xffffffff) else { return nil }
    guard dataLength > 0 else { return Data() }

    var imageData: Data = Data(count: Int(dataLength))
    try imageData.withUnsafeMutableBytes { (rawPtr: UnsafeMutableRawBufferPointer) in
      if let baseAddress = rawPtr.baseAddress
      {
        try decoder.read(Int(dataLength), into: baseAddress)
      }
    }
    return imageData
  }

  public func binaryEncode(to encoder: BinaryEncoder)
  {
    encodeHeaderAndThumbnail(to: encoder, encodeRepresentedObject: nil)
    encoder.encode(self.childNodes)
  }

  public func binaryEncode(to encoder: BinaryEncoder, encodeRepresentedObject: Bool, encodeChildren: Bool)
  {
    encodeHeaderAndThumbnail(to: encoder, encodeRepresentedObject: encodeRepresentedObject)

    if encodeChildren
    {
      encoder.encode(
        self.childNodes.filter { $0.representedObject.lazyStatus != .loading },
        encodeRepresentedObject: encodeRepresentedObject,
        encodeChildren: encodeChildren
      )
    }
    else
    {
      encoder.encode(Array<ProjectTreeNode>())
    }
  }

  public convenience init(fromBinary decoder: BinaryDecoder) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > ProjectTreeNode.classVersionNumber
    {
      throw iRASPAError.invalidArchiveVersion
    }

    let decodedDisplayName: String = try decoder.decode(String.self)
    let decodedIsEditable: Bool = try decoder.decode(Bool.self)
    let decodedIsDropEnabled: Bool = try decoder.decode(Bool.self)
    let decodedRepresentedObject: iRASPAProject = try decoder.decode(iRASPAProject.self)
    let decodedThumbnail: Data? = try ProjectTreeNode.decodeThumbnail(from: decoder, version: readVersionNumber)
    let decodedChildren: [ProjectTreeNode] = try decoder.decode([ProjectTreeNode].self)

    self.init(displayName: decodedDisplayName, representedObject: decodedRepresentedObject)
    self.isEditable = decodedIsEditable
    self.isDropEnabled = decodedIsDropEnabled
    self.thumbnail = decodedThumbnail
    self.childNodes = decodedChildren

    for child in self.childNodes
    {
      child.parentNode = self
    }
  }

  public convenience init(fromBinary decoder: BinaryDecoder, decodeRepresentedObject: Bool, decodeChildren: Bool) throws
  {
    let readVersionNumber: Int = try decoder.decode(Int.self)
    if readVersionNumber > ProjectTreeNode.classVersionNumber
    {
      throw iRASPAError.invalidArchiveVersion
    }

    let decodedDisplayName: String = try decoder.decode(String.self)
    let decodedIsEditable: Bool = try decoder.decode(Bool.self)
    let decodedIsDropEnabled: Bool = try decoder.decode(Bool.self)
    let decodedRepresentedObject: iRASPAProject = try decoder.decode(iRASPAProject.self, decodeRepresentedObject: decodeRepresentedObject)
    let decodedThumbnail: Data? = try ProjectTreeNode.decodeThumbnail(from: decoder, version: readVersionNumber)
    let decodedChildren: [ProjectTreeNode] = try decoder.decode(
      [ProjectTreeNode].self,
      decodeRepresentedObject: decodeRepresentedObject,
      decodeChildren: decodeChildren
    )

    self.init(displayName: decodedDisplayName, representedObject: decodedRepresentedObject)
    self.isEditable = decodedIsEditable
    self.isDropEnabled = decodedIsDropEnabled
    self.thumbnail = decodedThumbnail
    self.childNodes = decodedChildren

    for child in self.childNodes
    {
      child.parentNode = self
    }
  }
}

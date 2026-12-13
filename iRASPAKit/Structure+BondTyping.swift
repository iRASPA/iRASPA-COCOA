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
import SymmetryKit

// MARK: - Bond Typing & Connectivity Cleanup

extension Structure
{
  public func removeOverConnections(_ bonds: [SKBondNode]) -> [SKBondNode]
  {
    let groupByFirstAtom = Dictionary(grouping: bonds, by: { $0.atom1 })
    let groupBySecondAtom = Dictionary(grouping: bonds, by: { $0.atom2 })
    var groupByAtom = groupByFirstAtom.merging(groupBySecondAtom, uniquingKeysWith: +)

    for atomI in Array(groupByAtom.keys)
    {
      // check for atom type C, N, P, or S
      if Set<Int>([6, 7, 15, 16]).contains(atomI.asymmetricParentAtom.elementIdentifier),
         let currentBonds: [SKBondNode] = groupByAtom[atomI]
      {
        let connectivity: Int = currentBonds.count
        let maximumConnectivity: Int = PredefinedElements.sharedInstance.elementSet[atomI.asymmetricParentAtom.elementIdentifier].maximumUFFCoordination

        if connectivity > maximumConnectivity
        {
          let sorted: [SKBondNode] = currentBonds.sorted(by: { self.bondLength($0) < self.bondLength($1) })
          for bond in sorted[maximumConnectivity..<sorted.count]
          {
            groupByAtom[bond.atom1]?.removeObject(bond)
            groupByAtom[bond.atom2]?.removeObject(bond)
          }
        }
      }
    }

    return Array(Set(groupByAtom.flatMap { $0.value }))
  }

  public func typeBonds()
  {
    self.bondSetController.bonds.forEach { $0.bondOrder = 0 }
    let allBonds: [SKBondNode] = removeOverConnections(self.bondSetController.bonds)

    let groupByFirstAtom = Dictionary(grouping: allBonds, by: { $0.atom1 })
    let groupBySecondAtom = Dictionary(grouping: allBonds, by: { $0.atom2 })
    let groupByAtom = groupByFirstAtom.merging(groupBySecondAtom, uniquingKeysWith: +)
    groupByAtom.forEach { $0.key.valence = 0 }

    self.typeBondsHardRules(groupByAtom)
  }

  public func typeBondsHardRules(_ groupByAtom: Dictionary<SKAtomCopy, [SKBondNode]>)
  {
    // loop over atoms when the connectivity is 1
    for atom in groupByAtom
    {
      if atom.value.count == 1
      {
        // rule: If the atom is hydrogen or halogen (F, Cl, Br, I, At, Ts), Oij is set to 1
        if Set<Int>([1, 9, 17, 35, 53, 85, 117]).contains(atom.key.asymmetricParentAtom.elementIdentifier)
        {
          atom.value.first?.bondOrder = 1
        }

        // If the atom is sulfur and it connects to phosphorus, Oij is set to 2.
        if Set<Int>([16]).contains(atom.key.asymmetricParentAtom.elementIdentifier),
           Set<Int>([15]).contains(atom.value[0].otherAtom(atom.key).asymmetricParentAtom.elementIdentifier)
        {
          atom.value[0].bondOrder = 2
        }

        // If the atom is nitrogen and it connects to sulfur, Oij is set to 2.
        if Set<Int>([7]).contains(atom.key.asymmetricParentAtom.elementIdentifier),
           Set<Int>([16]).contains(atom.value[0].otherAtom(atom.key).asymmetricParentAtom.elementIdentifier)
        {
          atom.value.first?.bondOrder = 2
        }
      }
    }

    // loop over atoms when the connectivity is 2
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      let elementI: Int = atomI.asymmetricParentAtom.elementIdentifier
      if atom.value.count == 2
      {
        if elementI == 6
        {
          atomI.valence = 1
        }

        if elementI == 16
        {
          atomI.valence = 2
        }

        // Only C, N, P, S with connectivity 2 can form multiple bonds here (avoid marking O in Si-O-Si / C-O-H as double)
        guard Set<Int>([6, 7, 15, 16]).contains(elementI) else { continue }

        let firstBond: SKBondNode = atom.value[0]
        let secondBond: SKBondNode = atom.value[1]
        let atomJ: SKAtomCopy = firstBond.otherAtom(atomI)
        let atomK: SKAtomCopy = secondBond.otherAtom(atomI)
        let degJ: Int = groupByAtom[atomJ]?.count ?? 0
        let degK: Int = groupByAtom[atomK]?.count ?? 0
        let maxDeg: Int = max(degJ, degK)
        let elementJ: Int = atomJ.asymmetricParentAtom.elementIdentifier
        let elementK: Int = atomK.asymmetricParentAtom.elementIdentifier

        let isLinear: Bool = {
          let angle: Double = (180.0 / Double.pi) * self.bendAngle(atomJ, atomI, atomK)
          return (angle > 175.0) && (angle < 185.0)
        }()

        if firstBond.bondOrder == 1 && secondBond.bondOrder == 0
        {
          secondBond.bondOrder = (elementI == 6 && isLinear) ? 3 : 2
        }
        else if secondBond.bondOrder == 1 && firstBond.bondOrder == 0
        {
          firstBond.bondOrder = (elementI == 6 && isLinear) ? 3 : 2
        }
        else if maxDeg != 1
        {
          let jIsCN: Bool = (elementJ == 6 || elementJ == 7)
          let kIsCN: Bool = (elementK == 6 || elementK == 7)
          if (maxDeg == 2) && isLinear
          {
            if degJ < degK
            {
              firstBond.bondOrder = 3
              secondBond.bondOrder = 1
            }
            else if degK < degJ
            {
              firstBond.bondOrder = 1
              secondBond.bondOrder = 3
            }
            else
            {
              firstBond.bondOrder = 2
              secondBond.bondOrder = 2
            }
          }
          else if jIsCN && !kIsCN
          {
            firstBond.bondOrder = 2
            secondBond.bondOrder = 1
          }
          else if kIsCN && !jIsCN
          {
            firstBond.bondOrder = 1
            secondBond.bondOrder = 2
          }
          else
          {
            firstBond.bondOrder = 2
            secondBond.bondOrder = 2
          }
        }
      }
    }

    // loop over atoms when the connectivity is 3
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      if atom.value.count == 3
      {
        if Set<Int>([7, 15]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          if atom.value[0].otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
             let atomIconnectivity = groupByAtom[atom.value[0].otherAtom(atomI)]?.count, atomIconnectivity == 1
          {
            // fix to acid model
          }
          else if atom.value[1].otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
                  let atomKconnectivity = groupByAtom[atom.value[1].otherAtom(atomI)]?.count, atomKconnectivity == 1
          {
            // fix to acid model
          }
          else if atom.value[2].otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
                  let atomLconnectivity = groupByAtom[atom.value[2].otherAtom(atomI)]?.count, atomLconnectivity == 1
          {
            // fix to acid model
          }
          else
          {
            // Otherwise, set all bond orders to 1
            for bond in atom.value
            {
              bond.bondOrder = 1
            }
          }
        }

        // if the atom is S, Cl, Br, or I
        if Set<Int>([16, 17, 35, 53]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          for bond in atom.value
          {
            if bond.otherAtom(atomI).asymmetricParentAtom.elementIdentifier == 8,
               let atomJconnectivity = groupByAtom[bond.otherAtom(atomI)]?.count, atomJconnectivity == 1
            {
              // fix to acid model
            }
          }
        }

        // if the atom is C
        if Set<Int>([6]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
        }
      }
    }

    // loop over atoms when the connectivity is 4
    for atom in groupByAtom
    {
      let atomI: SKAtomCopy = atom.key
      if atom.value.count == 4
      {
        // if the atom is C or N
        if Set<Int>([6, 7]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          // maximum connections is 4, and when they are connected with 4 atoms, all the bonds should be single
          for bond in atom.value
          {
            bond.bondOrder = 1
          }
        } // if atom is P, S, Cl, Br, I
        else if Set<Int>([15, 16, 17, 35, 53]).contains(atomI.asymmetricParentAtom.elementIdentifier)
        {
          // fix to acid model
        }
      }
    }

    // Propagate computed copy bond orders onto each asymmetric bond's bondType
    for i in 0..<self.bondSetController.arrangedObjects.count
    {
      let orders: [Int] = self.bondSetController.arrangedObjects[i].copies.map { $0.bondOrder }
      guard let maxOrder: Int = orders.max(), maxOrder > 0 else { continue }
      switch maxOrder
      {
      case 1:
        self.bondSetController.arrangedObjects[i].bondType = .single
      case 2:
        self.bondSetController.arrangedObjects[i].bondType = .double
      case 3:
        self.bondSetController.arrangedObjects[i].bondType = .triple
      default:
        self.bondSetController.arrangedObjects[i].bondType = .partial_double
      }
    }
  }
}

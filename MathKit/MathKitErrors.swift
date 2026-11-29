//
//  MathKitErrors.swift
//  MathKit
//
//  Created by David Dubbeldam on 21/06/2021.
//  Copyright © 2021 David Dubbeldam. All rights reserved.
//

import Foundation

enum NumericalError: Error
{
  case logOfZero
  case divisionByZero
  case overflow
}

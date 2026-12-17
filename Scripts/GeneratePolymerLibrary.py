"""Rebuild iRASPA/PolymerLibrary.json with Python, RDKit and NumPy.

Run from the repository root. Coordinates are seed conformers for the chain
builder, in Å. One entry per discrete compound or specified repeat unit.
Pendant SMILES start at the atom bonded to the substituted backbone carbon.
Backbone SMILES run from the incoming to the outgoing connection, with the
outgoing bond denoted by [*:2]. No Python dependency in the application.
"""
import json
from pathlib import Path
import numpy as np
from rdkit import Chem
from rdkit.Chem import AllChem, rdMolTransforms, rdMolDescriptors

entries = []
seen = set()


def unit(family, name, code, fragment, kind="vinyl", extra="H", sites=1):
    entries.append((family, name, code, fragment, kind, extra, sites))


def acrylic(name, short, alcohol, meth=False, sites=1):
    unit("Acrylics", name, short, "C(=O)O" + alcohol, extra="C" if meth else "H", sites=sites)


# Use explicit chain lengths, including individual glycol oligomers.
alkyls = [
    ("Methyl", "M", "C"), ("Ethyl", "E", "CC"), ("n-Propyl", "nP", "CCC"),
    ("Isopropyl", "iP", "C(C)C"), ("n-Butyl", "nB", "CCCC"),
    ("Isobutyl", "iB", "CC(C)C"), ("sec-Butyl", "sB", "C(C)CC"),
    ("tert-Butyl", "tB", "C(C)(C)C"), ("n-Pentyl", "nPe", "CCCCC"),
    ("Isopentyl", "iPe", "CCC(C)C"), ("n-Hexyl", "nH", "CCCCCC"),
    ("n-Heptyl", "nHp", "C"*7), ("n-Octyl", "nO", "C"*8),
    ("2-Ethylhexyl", "2EH", "CC(CC)CCCC"), ("n-Nonyl", "nN", "C"*9),
    ("n-Decyl", "nD", "C"*10), ("Lauryl", "L", "C"*12),
    ("Myristyl", "My", "C"*14), ("Cetyl", "Ce", "C"*16), ("Stearyl", "St", "C"*18),
]
functional = [
    ("Cyclopentyl", "cPe", "C1CCCC1"), ("Cyclohexyl", "CH", "C1CCCCC1"),
    ("Cyclohexylmethyl", "CyHM", "CC1CCCCC1"), ("Phenyl", "Ph", "c1ccccc1"),
    ("Benzyl", "Bz", "Cc1ccccc1"), ("2-Phenoxyethyl", "PhOE", "CCOc1ccccc1"),
    ("2-Hydroxyethyl", "HE", "CCO"), ("2-Hydroxypropyl", "HP", "CC(O)C"),
    ("3-Hydroxypropyl", "3HP", "CCCO"), ("4-Hydroxybutyl", "4HB", "CCCCO"),
    ("6-Hydroxyhexyl", "6HH", "CCCCCCO"), ("2-Methoxyethyl", "MOE", "CCOC"),
    ("2-Ethoxyethyl", "EOE", "CCOCC"), ("2-Butoxyethyl", "BOE", "CCOCCCC"),
    ("2-(2-Methoxyethoxy)ethyl", "MDEG", "CCOCCOC"),
    ("2-(2-Ethoxyethoxy)ethyl", "EDEG", "CCOCCOCC"),
    ("Diethylene glycol mono", "DEG", "CCOCCO"), ("Triethylene glycol mono", "TEG", "CCOCCOCCO"),
    ("Glycidyl", "G", "CC1CO1"), ("Tetrahydrofurfuryl", "THF", "CC1CCCO1"),
    ("2-(Dimethylamino)ethyl", "DMAE", "CCN(C)C"), ("2-(Diethylamino)ethyl", "DEAE", "CCN(CC)CC"),
    ("2,2,2-Trifluoroethyl", "TFE", "CC(F)(F)F"), ("2-Chloroethyl", "ClE", "CCCl"),
    ("2-Cyanoethyl", "CNE", "CCC#N"), ("3-(Trimethoxysilyl)propyl", "TMSP", "CCC[Si](OC)(OC)OC"),
    ("Acetoacetoxyethyl", "AAE", "CCOC(=O)CC(C)=O"),
]
for meth in [False, True]:
    suffix = "methacrylate" if meth else "acrylate"
    abbr = "MA" if meth else "A"
    acrylic("Methacrylic acid" if meth else "Acrylic acid", "MAA" if meth else "AA", "", meth)
    for title, prefix, fragment in alkyls + functional:
        if meth and title == "Methyl":  # Native PMMA geometry
            continue
        name = title + ("" if title.endswith("mono") else " ") + suffix
        acrylic(name, prefix + abbr, fragment, meth)
    end = "OC(=O)C(C)=C" if meth else "OC(=O)C=C"
    for title, prefix, bridge in [
        ("Ethylene glycol", "EG", "CC"), ("Diethylene glycol", "DEG", "CCOCC"),
        ("Triethylene glycol", "TEG", "CCOCCOCC"), ("Tetraethylene glycol", "TTEG", "CCOCCOCCOCC"),
        ("1,2-Propanediol", "PG", "CC(C)"), ("1,3-Propanediol", "1,3-PD", "CCC"),
        ("1,4-Butanediol", "BD", "CCCC"), ("1,5-Pentanediol", "1,5-PeD", "CCCCC"),
        ("1,6-Hexanediol", "HD", "CCCCCC"), ("1,8-Octanediol", "OD", "C"*8),
        ("1,9-Nonanediol", "ND", "C"*9), ("1,10-Decanediol", "DD", "C"*10),
        ("1,12-Dodecanediol", "1,12-DD", "C"*12), ("Neopentyl glycol", "NPG", "CC(C)(C)C"),
        ("Bisphenol A", "BPA", "c1ccc(C(C)(C)c2ccc(cc2)"+end+")cc1"),
    ]:
        acrylic(title + " di" + suffix, prefix + "D" + abbr,
                bridge if prefix == "BPA" else bridge + end, meth, 2)
    for title, prefix, start, n in [
        ("Trimethylolpropane", "TMP", "CC(CC)(C@)C@", 3),
        ("Trimethylolethane", "TME", "CC(C)(C@)C@", 3),
        ("Glycerol", "Gly", "CC(@)C@", 3),
        ("Pentaerythritol", "PE", "CC(CO)(C@)C@", 3),
        ("Pentaerythritol", "PE", "CC(C@)(C@)C@", 4),
    ]:
        mult, token = ("tri", "T") if n == 3 else ("tetra", "4")
        acrylic(title + " " + mult + suffix, prefix + token + abbr, start.replace("@", end), meth, n)

# Other acrylic and vinyl monomers. Only the designated vinyl group is consumed.
unit("Acrylics", "Methacrylonitrile", "MAN", "C#N", extra="C")
for title, code, chain in [("Methyl","M","C"), ("Ethyl","E","CC"), ("n-Butyl","B","CCCC"), ("2-Octyl","2O","C(C)CCCCCC")]:
    unit("Acrylics", title + " 2-cyanoacrylate", code+"CA", "C(=O)O"+chain, extra="CN")
for title, code, group in [
    ("Acrylamide","AAm","N"), ("N-Methylacrylamide","NMAAm","NC"),
    ("N-Ethylacrylamide","NEAAm","NCC"), ("N-Isopropylacrylamide","NIPAM","NC(C)C"),
    ("N-tert-Butylacrylamide","NtBAm","NC(C)(C)C"), ("N-Phenylacrylamide","NPhAm","Nc1ccccc1"),
    ("N-Benzylacrylamide","NBzAm","NCc1ccccc1"), ("N,N-Dimethylacrylamide","DMAAm","N(C)C"),
    ("N,N-Diethylacrylamide","DEAAm","N(CC)CC"), ("N-(2-Hydroxyethyl)acrylamide","HEAm","NCCO"),
    ("N-(Hydroxymethyl)acrylamide","NMA","NCO"), ("N-Acryloylmorpholine","ACMO","N1CCOCC1"),
    ("N-(3-Dimethylaminopropyl)acrylamide","DMAPAm","NCCCN(C)C"),
    ("N,N′-Methylenebisacrylamide","MBAA","NCNC(=O)C=C"),
    ("N,N′-Ethylenebisacrylamide","EBAA","NCCNC(=O)C=C"),
    ("N,N′-Hexamethylenebisacrylamide","HMBAA","NCCCCCCNC(=O)C=C"),
]:
    unit("Amides", title, code, "C(=O)"+group, sites=2 if "C=C" in group else 1)
for title, code, group in [
    ("Methacrylamide","MAAm","N"), ("N-Methylmethacrylamide","NMMAAm","NC"),
    ("N-Isopropylmethacrylamide","NIPMAM","NC(C)C"), ("N,N-Dimethylmethacrylamide","DMMAAm","N(C)C"),
    ("N-(2-Hydroxyethyl)methacrylamide","HEMAm","NCCO"),
    ("N-(3-Dimethylaminopropyl)methacrylamide","DMAPMAm","NCCCN(C)C"),
]:
    unit("Amides", title, code, "C(=O)"+group, extra="C")
for i, word in enumerate(["But","Pent","Hex","Hept","Oct","Non","Dec","Undec","Dodec","Tridec",
                          "Tetradec","Pentadec","Hexadec","Heptadec","Octadec","Nonadec","Eicos"], 4):
    unit("Olefins", "1-"+word.lower()+"ene", f"C{i} α-olefin", "C"*(i-2))
for title, code, fragment in [
    ("3-Methyl-1-butene","3M1B","C(C)C"), ("4-Methyl-1-pentene","4M1P","CC(C)C"),
    ("3,3-Dimethyl-1-butene","3,3DM1B","C(C)(C)C"), ("Vinylcyclohexane","VCH","C1CCCCC1"),
]:
    unit("Olefins",title,code,fragment)
unit("Olefins","Isobutylene","PIB","C",extra="C")
for title, code, fragment in [
    ("Vinyl fluoride","VF","F"), ("Vinyl bromide","VBr","Br"),
    ("Vinyl acetate","VAc","OC(=O)C"), ("Vinyl formate","VFm","OC=O"),
    ("Vinyl propionate","VPr","OC(=O)CC"), ("Vinyl butyrate","VBu","OC(=O)CCC"),
    ("Vinyl pivalate","VPiv","OC(=O)C(C)(C)C"), ("Vinyl benzoate","VBz","OC(=O)c1ccccc1"),
    ("Vinyl laurate","VL","OC(=O)"+"C"*11), ("Vinyl stearate","VSt","OC(=O)"+"C"*17),
    ("N-Vinyl-2-pyrrolidone","NVP","N1CCCC1=O"), ("N-Vinylcaprolactam","NVCL","N1CCCCCC1=O"),
    ("N-Vinylformamide","NVF","NC=O"), ("N-Vinylacetamide","NVA","NC(=O)C"),
    ("2-Vinylpyridine","2VP","c1ccccn1"), ("4-Vinylpyridine","4VP","c1ccncc1"),
    ("4-Methylstyrene","4MS","c1ccc(C)cc1"), ("4-Methoxystyrene","4MOS","c1ccc(OC)cc1"),
    ("4-Hydroxystyrene","4HS","c1ccc(O)cc1"), ("4-Fluorostyrene","4FS","c1ccc(F)cc1"),
    ("4-Chlorostyrene","4ClS","c1ccc(Cl)cc1"), ("4-Bromostyrene","4BrS","c1ccc(Br)cc1"),
    ("4-tert-Butylstyrene","4tBS","c1ccc(C(C)(C)C)cc1"), ("4-Vinylbenzyl chloride","VBC","c1ccc(CCl)cc1"),
    ("4-Vinylbiphenyl","4VBP","c1ccc(-c2ccccc2)cc1"),
    ("1,4-Divinylbenzene","p-DVB","c1ccc(C=C)cc1"), ("1,3-Divinylbenzene","m-DVB","c1cc(C=C)ccc1"),
    ("Vinyltrimethoxysilane","VTMS","[Si](OC)(OC)OC"), ("Vinyltriethoxysilane","VTES","[Si](OCC)(OCC)OCC"),
]:
    unit("Vinyls", title, code, fragment, sites=2 if "DVB" in code else 1)
for title, code, fragment in alkyls[:10] + [("2-Chloroethyl","ClE","CCCl"),("2-Hydroxyethyl","HE","CCO"),
                                          ("Phenyl","Ph","c1ccccc1"),("Benzyl","Bz","Cc1ccccc1")]:
    unit("Vinyls", title+" vinyl ether", code+"VE", "O"+fragment)
unit("Vinyls","α-Methylstyrene","αMS","c1ccccc1",extra="C")
unit("Vinyls","Vinylidene fluoride","VDF","F",extra="F")
unit("Vinyls","Vinylidene chloride","VDC","Cl",extra="Cl")

# These templates encode the repeat after condensation, ring opening, or
# 1,4-addition. Both ports lie on the backbone, never on a pendant carbon.
for n in [3, 4, 5, 6, 7, 8, 9, 10, 11, 12]:
    unit("Amides", f"Nylon {n}", f"PA{n}", "N"+"C"*(n-1)+"C(=O)[*:2]", "amide")
for a,b in [(4,6),(4,10),(5,6),(6,6),(6,9),(6,10),(6,12),(10,10),(10,12),(12,12)]:
    unit("Amides", f"Nylon {a},{b}", f"PA{a},{b}", "N"+"C"*a+"NC(=O)"+"C"*(b-2)+"C(=O)[*:2]", "amide")
for name, code, body in [
    ("Glycolic acid", "PGA", "C"), ("L-Lactic acid", "PLLA", "[C@@H](C)"),
    ("D-Lactic acid", "PDLA", "[C@H](C)"), ("β-Propiolactone", "PPL", "CC"),
    ("γ-Butyrolactone", "P4HB", "CCC"), ("δ-Valerolactone", "PVL", "CCCC"),
    ("ε-Caprolactone", "PCL", "CCCCC"), ("12-Hydroxydodecanoic acid", "P12HD", "C"*11),
    ("(R)-3-Hydroxybutyric acid", "PHB", "[C@H](C)C"), ("(R)-3-Hydroxyvaleric acid", "PHV", "[C@H](CC)C"),
    ("Ethylene terephthalate", "PET", "CCOC(=O)c1ccc(cc1)"),
    ("Trimethylene terephthalate", "PTT", "CCCOC(=O)c1ccc(cc1)"),
    ("Butylene terephthalate", "PBT", "CCCCOC(=O)c1ccc(cc1)"),
    ("Ethylene isophthalate", "PEI", "CCOC(=O)c1cccc(c1)"),
    ("Ethylene succinate", "PES", "CCOC(=O)CC"), ("Butylene succinate", "PBS", "CCCCOC(=O)CC"),
    ("Ethylene adipate", "PEAd", "CCOC(=O)CCCC"), ("Butylene adipate", "PBAd", "CCCCOC(=O)CCCC"),
    ("Hexamethylene adipate", "PHA", "CCCCCCOC(=O)CCCC"),
    ("Butylene sebacate", "PBSe", "CCCCOC(=O)"+"C"*8),
]:
    unit("Esters", name, code, "O"+body+"C(=O)[*:2]", "ester")
for name, code, branches in [
    ("Dimethylsiloxane", "PDMS", "(C)(C)"), ("Diethylsiloxane", "PDES", "(CC)(CC)"),
    ("Di-n-propylsiloxane", "PDPrS", "(CCC)(CCC)"), ("Methylhydrosiloxane", "PMHS", "(C)([H])"),
    ("Methylphenylsiloxane", "PMPS", "(C)(c1ccccc1)"), ("Diphenylsiloxane", "PDPS", "(c1ccccc1)(c1ccccc1)"),
    ("Methylvinylsiloxane", "PMVS", "(C)(C=C)"), ("Methylethylsiloxane", "PMES", "(C)(CC)"),
    ("Methyl(3,3,3-trifluoropropyl)siloxane", "PMTFPS", "(C)(CCC(F)(F)F)"),
    ("Methyl(3-aminopropyl)siloxane", "PMAPS", "(C)(CCCN)"),
]:
    unit("Siloxanes", name, code, "O[Si]"+branches+"[*:2]", "siloxane")
for title, code, group in [("1,3-Butadiene","BD",""), ("Isoprene","IP","(C)"),
                           ("Chloroprene","CP","(Cl)"), ("2-Ethyl-1,3-butadiene","EBD","(CC)"),
                           ("2,3-Dimethyl-1,3-butadiene","DMBD","(C)")]:
    for cis in [False, True]:
        side = "(C)" if code == "DMBD" else ""
        mode = "cis" if cis else "trans"
        unit("Dienes", f"{title} · {mode}-1,4", f"{mode}-{code}",
             "C/C"+group+"=C"+side+("\\" if cis else "/")+"C[*:2]", "diene")
unit("Dienes","1,3-Butadiene · 1,2","1,2-BD","C=C",sites=2)
unit("Dienes","Isoprene · 3,4","3,4-IP","C(C)=C",sites=2)

# Pyranose ring order C5-O-C1-C2-C3-C4. The glycosidic oxygen belongs to
# the incoming end, the outgoing hydroxyl is supplied by the next repeat.
for name, code, ring in [
    ("β-D-Glucose (1→4) · cellulose","Cellulose","OC[C@H]1O[C@@H](X)[C@H](O)[C@@H](O)[C@@H]1Y"),
    ("α-D-Glucose (1→4) · amylose","Amylose","OC[C@H]1O[C@H](X)[C@H](O)[C@@H](O)[C@@H]1Y"),
    ("β-D-Glucose (1→3) · curdlan","Curdlan","OC[C@H]1O[C@@H](X)[C@H](O)[C@@H](Y)[C@@H]1O"),
    ("α-D-Glucose (1→6) · dextran","Dextran","YC[C@H]1O[C@H](X)[C@H](O)[C@@H](O)[C@@H]1O"),
    ("β-D-Mannose (1→4) · mannan","Mannan","OC[C@H]1O[C@@H](X)[C@@H](O)[C@@H](O)[C@@H]1Y"),
    ("β-D-Galactose (1→4) · galactan","Galactan","OC[C@H]1O[C@@H](X)[C@H](O)[C@@H](O)[C@H]1Y"),
    ("β-D-Xylose (1→4) · xylan","Xylan","C1O[C@@H](X)[C@H](O)[C@@H](O)[C@@H]1Y"),
    ("N-Acetyl-D-glucosamine β(1→4) · chitin","Chitin","OC[C@H]1O[C@@H](X)[C@H](NC(C)=O)[C@@H](O)[C@@H]1Y"),
    ("D-Glucosamine β(1→4) · chitosan","Chitosan","OC[C@H]1O[C@@H](X)[C@H](N)[C@@H](O)[C@@H]1Y"),
]:
    unit("Carbohydrates and Saccharides", name, code, ring.replace("X","O[CH3:9]").replace("Y","[*:2]"), "sugar")


def normalized(v):
    return v / np.linalg.norm(v)


def generate(entry):
    family, name, code, fragment, kind, extra, sites = entry
    incoming = {"vinyl":"[CH3:9]", "sugar":"", "amide":"[CH:9](=O)", "ester":"[CH:9](=O)",
                "siloxane":"[SiH3:9]", "diene":"[CH3:9]", "thiol":"[CH3:9]", "acceptor":"[SH:9]"}[kind]
    outgoing = {"amide":"[NH2:2]", "diene":"[CH3:2]", "thiol":"[CH3:2]", "acceptor":"[SH:2]"}.get(kind, "[OH:2]")
    smiles = incoming + fragment.replace("[*:2]", outgoing)
    molecule = Chem.MolFromSmiles(smiles)
    assert molecule and not any(a.GetNumRadicalElectrons() for a in molecule.GetAtoms()), name
    # The virtual neighbors set attachment directions, and are omitted from the template.
    labels = {a.GetAtomMapNum(): a.GetIdx() for a in molecule.GetAtoms()}
    left, right = labels[9], labels.get(2)
    start = next(a.GetIdx() for a in molecule.GetAtomWithIdx(left).GetNeighbors() if a.GetSymbol() != "O" or
                 molecule.GetBondBetweenAtoms(left, a.GetIdx()).GetBondTypeAsDouble() == 1)
    vinyl = kind == "vinyl"
    ends = set([left])
    if not vinyl:
        ends.add(right)
        path = list(Chem.GetShortestPath(molecule, left, right))[1:-1]
    else:
        path = [start]
    if kind in ("amide", "ester"):
        ends.add(1)  # carbonyl O on the incoming formyl cap
    if vinyl:
        # Check the free monomer's valence and count the remaining non-aromatic C=C bonds.
        alpha = {"H":"C=C", "C":"C=C(C)", "CN":"C=C(C#N)", "Cl":"C=C(Cl)", "F":"C=C(F)"}[extra]
        free = Chem.MolFromSmiles(alpha + fragment)
        assert free and len(free.GetSubstructMatches(Chem.MolFromSmarts("[C]=[C]"))) == sites, name
        key = Chem.MolToSmiles(free)
        assert key not in seen, name
        seen.add(key)
    mol = Chem.AddHs(molecule)
    for i in list(ends):
        ends.update(a.GetIdx() for a in mol.GetAtomWithIdx(i).GetNeighbors() if a.GetAtomicNum() == 1)
    indices = path + [a.GetIdx() for a in mol.GetAtoms() if a.GetIdx() not in ends and a.GetIdx() not in path]
    assert len(indices) + len(ends) == mol.GetNumAtoms()
    idx = {i:j for j,i in enumerate(indices)}
    params = AllChem.ETKDGv3()
    params.randomSeed = 31873
    params.useRandomCoords = True
    params.numThreads = 1
    assert AllChem.EmbedMolecule(mol, params) == 0, name
    # Straighten acyclic bonds on the longest path before relaxation.
    far = right if not vinyl else max(indices, key=lambda i: len(Chem.GetShortestPath(mol, left, i)))
    spine = Chem.GetShortestPath(mol, left, far)
    conf = mol.GetConformer()
    for a,b,c,d in zip(spine,spine[1:],spine[2:],spine[3:]):
        edge = mol.GetBondBetweenAtoms(b,c)
        if edge.GetBondTypeAsDouble() == 1 and not edge.IsInRing() and all(
                mol.GetAtomWithIdx(i).GetHybridization() != Chem.HybridizationType.SP for i in [b,c]):
            rdMolTransforms.SetDihedralDeg(conf,a,b,c,d,180)
    if AllChem.MMFFHasAllMoleculeParams(mol):
        AllChem.MMFFOptimizeMolecule(mol, maxIters=600)
    else:
        AllChem.UFFOptimizeMolecule(mol, maxIters=600)
    points = conf.GetPositions()
    origin = points[left if vinyl else start]
    x = normalized(points[start] - points[left])
    projected = points[indices] - origin
    radial = projected - np.outer(projected @ x, x)
    y = radial[np.argmax(np.linalg.norm(radial,axis=1))]
    if np.linalg.norm(y) < 1.e-6:
        y = np.cross(x, np.eye(3)[np.argmin(abs(x))])
    axes = np.stack([x, normalized(y), normalized(np.cross(x, y))], axis=1)
    def vector(v):
        assert np.isfinite(v).all(), name
        return (v @ axes).round(6).tolist()
    data = dict(family=family, name=name, code=code, kind=kind,
                elements=[mol.GetAtomWithIdx(i).GetAtomicNum() for i in indices],
                positions=[vector(points[i]-origin) for i in indices], bonds=[])
    if vinyl:
        data.update(extra=extra, sites=sites, formula=rdMolDescriptors.CalcMolFormula(free))
    else:
        data.update(pathCount=len(path), exit=vector(normalized(points[right]-points[path[-1]])))
    for bond in mol.GetBonds():
        a,b = bond.GetBeginAtomIdx(), bond.GetEndAtomIdx()
        if a in idx and b in idx:
            data["bonds"].append([idx[a], idx[b], int(bond.GetBondTypeAsDouble()*2)])
    assert len(data["bonds"]) >= len(indices)-1
    if kind == "acceptor":
        data["kind"] = "thiol"
    if vinyl and family == "Acrylics" and sites == 2 and extra == "H":
        # Alternating thiol–Michael product. Exclude both virtual neighbors
        # and cap the two terminal sulfur atoms at assembly time.
        assert fragment.count("OC(=O)C=C") == 1
        reduced = "CC" + fragment.replace("OC(=O)C=C", "OC(=O)CC[*:2]")
        data["michael"] = [
            generate(("Thiols", "1,6-Hexanedithiol", "HDT", "SCCCCCCS[*:2]", "thiol", None, 0)),
            generate((family, name, code, reduced, "acceptor", None, 0))
        ]
    return data


if __name__ == "__main__":
    assert len({e[1] for e in entries}) == len({e[2] for e in entries}) == len(entries)
    lines = [json.dumps(generate(entry), ensure_ascii=False, separators=(",",":")) for entry in entries]
    Path("iRASPA/PolymerLibrary.json").write_text("[\n"+",\n".join(lines)+"\n]\n", encoding="utf-8")
    print(f"Generated {len(lines)} repeat templates.")

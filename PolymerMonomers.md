# Polymer Builder library

Open **Monomer A** or **Monomer B**. Choose a family on the left, then double-click a monomer on the right or click **Use Monomer**. Search covers all 308 entries by name, code or formula. The family counts follow the search. For **Monomer B**, only compatible partners for A appear. Codes are picker labels, including some conventional polymer abbreviations. The full name identifies each entry.

## How the builder connects units

Vinyl addition consumes one double bond per repeat. In **Comb** mode each [HDDA](https://www.arkema.com/files/live/sites/shared_arkema/files/downloads/socialresponsability/safety-summuries/photocure-resins-sr-238-hdda-hexane-16-diol-diacrylate-gps-2013-04-11-v0.pdf) unit retains a pendant acrylate. Vinyl chains support finite or periodic geometry. If bulky groups clash, the extended chain can adopt a twist, shown below the settings.

### Building with multifunctional monomers

Select HDDA as **Monomer A** and enter 12 units. The **Growth** row offers two mechanisms. For background, see the studies of [radical HDDA networks](https://doi.org/10.1039/C8SM00451J) and [thiol–Michael addition with excess dithiol](https://pure.tue.nl/ws/portalfiles/portal/306332890/20230915_Lugger_hf.pdf#page=42).

- **Radical addition → Comb** creates a single vinyl backbone with 12 unreacted pendant double bonds.
- **Radical addition → Branched** joins primary chains only while they are in separate connected components. Three chains can form at most two such links.
- **Radical addition → Cross-linked** can also link groups already connected through other bonds. Clear **Allow intramolecular loops** to prohibit these cycles. The main RenderView highlights the new junctions in pink and remaining reactive double bonds in teal. Ribbons follow the original primary chains.
- **Thiol–Michael → Linear** connects both ends of each diacrylate to 1,6-hexanedithiol (HDT). A finite chain with 12 diacrylates uses 13 dithiols, leaving one –SH group at each end. This option is available for the 15 supported diacrylates when a single library monomer is selected. The builder supplies HDT automatically.

### Network settings and limits

**Units/chain** sets the degree of polymerization of each primary chain. The builder packs parallel copies of the same sequence and conformation. Choose 1–16 chains, with at most 512 total repeats. One chain requires loops. The seed controls the packing offset and the order in which eligible pairs are tried. Periodic chains continue along the cell's *a* axis. The builder checks distances across that seam and leaves the specified transverse gap.

**Pendant conversion** targets the fraction of remaining vinyl groups consumed after primary-chain construction. For three 12-unit HDDA chains, 50% means 18 of 36 pendant groups, or nine links. That corresponds to 75% of all initial vinyl groups. The builder rounds down to whole pairs and reports the achieved conversion and number of connected components. A result with multiple components still contains separate molecules.

Each link represents a short, hydrogen-capped secondary strand. The builder reduces two pendant C=C bonds to single bonds, joins the substituted carbon of one group to the terminal carbon of the other, and adds two end hydrogens. The cutoff applies to the reacting carbons **before** local fitting. The builder rejects strained fits and short contacts. Eligible pairs, packing, and loop restrictions may limit conversion. Try another seed or cutoff if the target is missed.

This is a geometric starting model. It does not predict cure kinetics, density, gelation, or the distribution of strand lengths. Relax the structure with a suitable force field before quantitative use.

### Other repeat geometries

Other entries describe the connected repeat directly. These produce finite chains with fixed internal repeat geometries. For example, [nylon 6,6 and PET](https://chem.libretexts.org/Bookshelves/Introductory_Chemistry/Fundamentals_of_General_Organic_and_Biological_Chemistry_%28LibreTexts%29/17%3A_Carboxylic_Acids_and_their_Derivatives/17.05%3A_Polyamides_and_Polyesters) each represent the combined repeat from two precursors. Saccharide names specify the linkage and stereochemistry, including [α-D-glucose](https://www.ebi.ac.uk/chebi/CHEBI:17925) and [β-D-glucose](https://www.ebi.ac.uk/chebi/CHEBI:15903). The coordinates are starting geometries. Relax the structure before using it for quantitative modeling.

## Families

- [Acrylics](#acrylics) (142)
- [Amides](#amides) (42)
- [Carbohydrates and Saccharides](#carbohydrates-and-saccharides) (9)
- [Dienes](#dienes) (12)
- [Esters](#esters) (20)
- [Olefins](#olefins) (25)
- [Siloxanes](#siloxanes) (10)
- [Vinyls](#vinyls) (48)

## Acrylics

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| DDDA | 1,10-Decanediol diacrylate | Vinyl addition · 1 pendant C=C |
| DDDMA | 1,10-Decanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| 1,12-DDDA | 1,12-Dodecanediol diacrylate | Vinyl addition · 1 pendant C=C |
| 1,12-DDDMA | 1,12-Dodecanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| PGDA | 1,2-Propanediol diacrylate | Vinyl addition · 1 pendant C=C |
| PGDMA | 1,2-Propanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| 1,3-PDDA | 1,3-Propanediol diacrylate | Vinyl addition · 1 pendant C=C |
| 1,3-PDDMA | 1,3-Propanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| BDDA | 1,4-Butanediol diacrylate | Vinyl addition · 1 pendant C=C |
| BDDMA | 1,4-Butanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| 1,5-PeDDA | 1,5-Pentanediol diacrylate | Vinyl addition · 1 pendant C=C |
| 1,5-PeDDMA | 1,5-Pentanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| HDDA | 1,6-Hexanediol diacrylate | Vinyl addition · 1 pendant C=C |
| HDDMA | 1,6-Hexanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| ODDA | 1,8-Octanediol diacrylate | Vinyl addition · 1 pendant C=C |
| ODDMA | 1,8-Octanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| NDDA | 1,9-Nonanediol diacrylate | Vinyl addition · 1 pendant C=C |
| NDDMA | 1,9-Nonanediol dimethacrylate | Vinyl addition · 1 pendant C=C |
| TFEA | 2,2,2-Trifluoroethyl acrylate | Vinyl addition |
| TFEMA | 2,2,2-Trifluoroethyl methacrylate | Vinyl addition |
| EDEGA | 2-(2-Ethoxyethoxy)ethyl acrylate | Vinyl addition |
| EDEGMA | 2-(2-Ethoxyethoxy)ethyl methacrylate | Vinyl addition |
| MDEGA | 2-(2-Methoxyethoxy)ethyl acrylate | Vinyl addition |
| MDEGMA | 2-(2-Methoxyethoxy)ethyl methacrylate | Vinyl addition |
| DEAEA | 2-(Diethylamino)ethyl acrylate | Vinyl addition |
| DEAEMA | 2-(Diethylamino)ethyl methacrylate | Vinyl addition |
| DMAEA | 2-(Dimethylamino)ethyl acrylate | Vinyl addition |
| DMAEMA | 2-(Dimethylamino)ethyl methacrylate | Vinyl addition |
| BOEA | 2-Butoxyethyl acrylate | Vinyl addition |
| BOEMA | 2-Butoxyethyl methacrylate | Vinyl addition |
| ClEA | 2-Chloroethyl acrylate | Vinyl addition |
| ClEMA | 2-Chloroethyl methacrylate | Vinyl addition |
| CNEA | 2-Cyanoethyl acrylate | Vinyl addition |
| CNEMA | 2-Cyanoethyl methacrylate | Vinyl addition |
| EOEA | 2-Ethoxyethyl acrylate | Vinyl addition |
| EOEMA | 2-Ethoxyethyl methacrylate | Vinyl addition |
| 2EHA | 2-Ethylhexyl acrylate | Vinyl addition |
| 2EHMA | 2-Ethylhexyl methacrylate | Vinyl addition |
| HEA | 2-Hydroxyethyl acrylate | Vinyl addition |
| HEMA | 2-Hydroxyethyl methacrylate | Vinyl addition |
| HPA | 2-Hydroxypropyl acrylate | Vinyl addition |
| HPMA | 2-Hydroxypropyl methacrylate | Vinyl addition |
| MOEA | 2-Methoxyethyl acrylate | Vinyl addition |
| MOEMA | 2-Methoxyethyl methacrylate | Vinyl addition |
| 2OCA | 2-Octyl 2-cyanoacrylate | Vinyl addition |
| PhOEA | 2-Phenoxyethyl acrylate | Vinyl addition |
| PhOEMA | 2-Phenoxyethyl methacrylate | Vinyl addition |
| TMSPA | 3-(Trimethoxysilyl)propyl acrylate | Vinyl addition |
| TMSPMA | 3-(Trimethoxysilyl)propyl methacrylate | Vinyl addition |
| 3HPA | 3-Hydroxypropyl acrylate | Vinyl addition |
| 3HPMA | 3-Hydroxypropyl methacrylate | Vinyl addition |
| 4HBA | 4-Hydroxybutyl acrylate | Vinyl addition |
| 4HBMA | 4-Hydroxybutyl methacrylate | Vinyl addition |
| 6HHA | 6-Hydroxyhexyl acrylate | Vinyl addition |
| 6HHMA | 6-Hydroxyhexyl methacrylate | Vinyl addition |
| AAEA | Acetoacetoxyethyl acrylate | Vinyl addition |
| AAEMA | Acetoacetoxyethyl methacrylate | Vinyl addition |
| AA | Acrylic acid | Vinyl addition |
| PAN | Acrylonitrile | Vinyl addition |
| BzA | Benzyl acrylate | Vinyl addition |
| BzMA | Benzyl methacrylate | Vinyl addition |
| BPADA | Bisphenol A diacrylate | Vinyl addition · 1 pendant C=C |
| BPADMA | Bisphenol A dimethacrylate | Vinyl addition · 1 pendant C=C |
| CeA | Cetyl acrylate | Vinyl addition |
| CeMA | Cetyl methacrylate | Vinyl addition |
| CHA | Cyclohexyl acrylate | Vinyl addition |
| CHMA | Cyclohexyl methacrylate | Vinyl addition |
| CyHMA | Cyclohexylmethyl acrylate | Vinyl addition |
| CyHMMA | Cyclohexylmethyl methacrylate | Vinyl addition |
| cPeA | Cyclopentyl acrylate | Vinyl addition |
| cPeMA | Cyclopentyl methacrylate | Vinyl addition |
| DEGDA | Diethylene glycol diacrylate | Vinyl addition · 1 pendant C=C |
| DEGDMA | Diethylene glycol dimethacrylate | Vinyl addition · 1 pendant C=C |
| DEGA | Diethylene glycol monoacrylate | Vinyl addition |
| DEGMA | Diethylene glycol monomethacrylate | Vinyl addition |
| ECA | Ethyl 2-cyanoacrylate | Vinyl addition |
| EA | Ethyl acrylate | Vinyl addition |
| EMA | Ethyl methacrylate | Vinyl addition |
| EGDA | Ethylene glycol diacrylate | Vinyl addition · 1 pendant C=C |
| EGDMA | Ethylene glycol dimethacrylate | Vinyl addition · 1 pendant C=C |
| GlyTA | Glycerol triacrylate | Vinyl addition · 2 pendant C=C |
| GlyTMA | Glycerol trimethacrylate | Vinyl addition · 2 pendant C=C |
| GA | Glycidyl acrylate | Vinyl addition |
| GMA | Glycidyl methacrylate | Vinyl addition |
| iBA | Isobutyl acrylate | Vinyl addition |
| iBMA | Isobutyl methacrylate | Vinyl addition |
| iPeA | Isopentyl acrylate | Vinyl addition |
| iPeMA | Isopentyl methacrylate | Vinyl addition |
| iPA | Isopropyl acrylate | Vinyl addition |
| iPMA | Isopropyl methacrylate | Vinyl addition |
| LA | Lauryl acrylate | Vinyl addition |
| LMA | Lauryl methacrylate | Vinyl addition |
| MAA | Methacrylic acid | Vinyl addition |
| MAN | Methacrylonitrile | Vinyl addition |
| MCA | Methyl 2-cyanoacrylate | Vinyl addition |
| MA | Methyl acrylate | Vinyl addition |
| PMMA | Methyl methacrylate | Vinyl addition |
| MyA | Myristyl acrylate | Vinyl addition |
| MyMA | Myristyl methacrylate | Vinyl addition |
| BCA | n-Butyl 2-cyanoacrylate | Vinyl addition |
| nBA | n-Butyl acrylate | Vinyl addition |
| nBMA | n-Butyl methacrylate | Vinyl addition |
| nDA | n-Decyl acrylate | Vinyl addition |
| nDMA | n-Decyl methacrylate | Vinyl addition |
| nHpA | n-Heptyl acrylate | Vinyl addition |
| nHpMA | n-Heptyl methacrylate | Vinyl addition |
| nHA | n-Hexyl acrylate | Vinyl addition |
| nHMA | n-Hexyl methacrylate | Vinyl addition |
| nNA | n-Nonyl acrylate | Vinyl addition |
| nNMA | n-Nonyl methacrylate | Vinyl addition |
| nOA | n-Octyl acrylate | Vinyl addition |
| nOMA | n-Octyl methacrylate | Vinyl addition |
| nPeA | n-Pentyl acrylate | Vinyl addition |
| nPeMA | n-Pentyl methacrylate | Vinyl addition |
| nPA | n-Propyl acrylate | Vinyl addition |
| nPMA | n-Propyl methacrylate | Vinyl addition |
| NPGDA | Neopentyl glycol diacrylate | Vinyl addition · 1 pendant C=C |
| NPGDMA | Neopentyl glycol dimethacrylate | Vinyl addition · 1 pendant C=C |
| PE4A | Pentaerythritol tetraacrylate | Vinyl addition · 3 pendant C=C |
| PE4MA | Pentaerythritol tetramethacrylate | Vinyl addition · 3 pendant C=C |
| PETA | Pentaerythritol triacrylate | Vinyl addition · 2 pendant C=C |
| PETMA | Pentaerythritol trimethacrylate | Vinyl addition · 2 pendant C=C |
| PhA | Phenyl acrylate | Vinyl addition |
| PhMA | Phenyl methacrylate | Vinyl addition |
| sBA | sec-Butyl acrylate | Vinyl addition |
| sBMA | sec-Butyl methacrylate | Vinyl addition |
| StA | Stearyl acrylate | Vinyl addition |
| StMA | Stearyl methacrylate | Vinyl addition |
| tBA | tert-Butyl acrylate | Vinyl addition |
| tBMA | tert-Butyl methacrylate | Vinyl addition |
| TTEGDA | Tetraethylene glycol diacrylate | Vinyl addition · 1 pendant C=C |
| TTEGDMA | Tetraethylene glycol dimethacrylate | Vinyl addition · 1 pendant C=C |
| THFA | Tetrahydrofurfuryl acrylate | Vinyl addition |
| THFMA | Tetrahydrofurfuryl methacrylate | Vinyl addition |
| TEGDA | Triethylene glycol diacrylate | Vinyl addition · 1 pendant C=C |
| TEGDMA | Triethylene glycol dimethacrylate | Vinyl addition · 1 pendant C=C |
| TEGA | Triethylene glycol monoacrylate | Vinyl addition |
| TEGMA | Triethylene glycol monomethacrylate | Vinyl addition |
| TMETA | Trimethylolethane triacrylate | Vinyl addition · 2 pendant C=C |
| TMETMA | Trimethylolethane trimethacrylate | Vinyl addition · 2 pendant C=C |
| TMPTA | Trimethylolpropane triacrylate | Vinyl addition · 2 pendant C=C |
| TMPTMA | Trimethylolpropane trimethacrylate | Vinyl addition · 2 pendant C=C |

## Amides

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| AAm | Acrylamide | Vinyl addition |
| MAAm | Methacrylamide | Vinyl addition |
| DEAAm | N,N-Diethylacrylamide | Vinyl addition |
| DMAAm | N,N-Dimethylacrylamide | Vinyl addition |
| DMMAAm | N,N-Dimethylmethacrylamide | Vinyl addition |
| EBAA | N,N′-Ethylenebisacrylamide | Vinyl addition · 1 pendant C=C |
| HMBAA | N,N′-Hexamethylenebisacrylamide | Vinyl addition · 1 pendant C=C |
| MBAA | N,N′-Methylenebisacrylamide | Vinyl addition · 1 pendant C=C |
| HEAm | N-(2-Hydroxyethyl)acrylamide | Vinyl addition |
| HEMAm | N-(2-Hydroxyethyl)methacrylamide | Vinyl addition |
| DMAPAm | N-(3-Dimethylaminopropyl)acrylamide | Vinyl addition |
| DMAPMAm | N-(3-Dimethylaminopropyl)methacrylamide | Vinyl addition |
| NMA | N-(Hydroxymethyl)acrylamide | Vinyl addition |
| ACMO | N-Acryloylmorpholine | Vinyl addition |
| NBzAm | N-Benzylacrylamide | Vinyl addition |
| NEAAm | N-Ethylacrylamide | Vinyl addition |
| NIPAM | N-Isopropylacrylamide | Vinyl addition |
| NIPMAM | N-Isopropylmethacrylamide | Vinyl addition |
| NMAAm | N-Methylacrylamide | Vinyl addition |
| NMMAAm | N-Methylmethacrylamide | Vinyl addition |
| NPhAm | N-Phenylacrylamide | Vinyl addition |
| NtBAm | N-tert-Butylacrylamide | Vinyl addition |
| PA10 | Nylon 10 | Amide |
| PA10,10 | Nylon 10,10 | Amide |
| PA10,12 | Nylon 10,12 | Amide |
| PA11 | Nylon 11 | Amide |
| PA12 | Nylon 12 | Amide |
| PA12,12 | Nylon 12,12 | Amide |
| PA3 | Nylon 3 | Amide |
| PA4 | Nylon 4 | Amide |
| PA4,10 | Nylon 4,10 | Amide |
| PA4,6 | Nylon 4,6 | Amide |
| PA5 | Nylon 5 | Amide |
| PA5,6 | Nylon 5,6 | Amide |
| PA6 | Nylon 6 | Amide |
| PA6,10 | Nylon 6,10 | Amide |
| PA6,12 | Nylon 6,12 | Amide |
| PA6,6 | Nylon 6,6 | Amide |
| PA6,9 | Nylon 6,9 | Amide |
| PA7 | Nylon 7 | Amide |
| PA8 | Nylon 8 | Amide |
| PA9 | Nylon 9 | Amide |

## Carbohydrates and Saccharides

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| Chitosan | D-Glucosamine β(1→4) · chitosan | Glycosidic |
| Chitin | N-Acetyl-D-glucosamine β(1→4) · chitin | Glycosidic |
| Amylose | α-D-Glucose (1→4) · amylose | Glycosidic |
| Dextran | α-D-Glucose (1→6) · dextran | Glycosidic |
| Galactan | β-D-Galactose (1→4) · galactan | Glycosidic |
| Curdlan | β-D-Glucose (1→3) · curdlan | Glycosidic |
| Cellulose | β-D-Glucose (1→4) · cellulose | Glycosidic |
| Mannan | β-D-Mannose (1→4) · mannan | Glycosidic |
| Xylan | β-D-Xylose (1→4) · xylan | Glycosidic |

## Dienes

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| 1,2-BD | 1,3-Butadiene · 1,2 | Vinyl addition · 1 pendant C=C |
| cis-BD | 1,3-Butadiene · cis-1,4 | 1,4 addition |
| trans-BD | 1,3-Butadiene · trans-1,4 | 1,4 addition |
| cis-DMBD | 2,3-Dimethyl-1,3-butadiene · cis-1,4 | 1,4 addition |
| trans-DMBD | 2,3-Dimethyl-1,3-butadiene · trans-1,4 | 1,4 addition |
| cis-EBD | 2-Ethyl-1,3-butadiene · cis-1,4 | 1,4 addition |
| trans-EBD | 2-Ethyl-1,3-butadiene · trans-1,4 | 1,4 addition |
| cis-CP | Chloroprene · cis-1,4 | 1,4 addition |
| trans-CP | Chloroprene · trans-1,4 | 1,4 addition |
| 3,4-IP | Isoprene · 3,4 | Vinyl addition · 1 pendant C=C |
| cis-IP | Isoprene · cis-1,4 | 1,4 addition |
| trans-IP | Isoprene · trans-1,4 | 1,4 addition |

## Esters

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| PHB | (R)-3-Hydroxybutyric acid | Ester |
| PHV | (R)-3-Hydroxyvaleric acid | Ester |
| P12HD | 12-Hydroxydodecanoic acid | Ester |
| PBAd | Butylene adipate | Ester |
| PBSe | Butylene sebacate | Ester |
| PBS | Butylene succinate | Ester |
| PBT | Butylene terephthalate | Ester |
| PDLA | D-Lactic acid | Ester |
| PEAd | Ethylene adipate | Ester |
| PEI | Ethylene isophthalate | Ester |
| PES | Ethylene succinate | Ester |
| PET | Ethylene terephthalate | Ester |
| PGA | Glycolic acid | Ester |
| PHA | Hexamethylene adipate | Ester |
| PLLA | L-Lactic acid | Ester |
| PTT | Trimethylene terephthalate | Ester |
| PPL | β-Propiolactone | Ester |
| P4HB | γ-Butyrolactone | Ester |
| PVL | δ-Valerolactone | Ester |
| PCL | ε-Caprolactone | Ester |

## Olefins

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| C4 α-olefin | 1-butene | Vinyl addition |
| C10 α-olefin | 1-decene | Vinyl addition |
| C12 α-olefin | 1-dodecene | Vinyl addition |
| C20 α-olefin | 1-eicosene | Vinyl addition |
| C17 α-olefin | 1-heptadecene | Vinyl addition |
| C7 α-olefin | 1-heptene | Vinyl addition |
| C16 α-olefin | 1-hexadecene | Vinyl addition |
| C6 α-olefin | 1-hexene | Vinyl addition |
| C19 α-olefin | 1-nonadecene | Vinyl addition |
| C9 α-olefin | 1-nonene | Vinyl addition |
| C18 α-olefin | 1-octadecene | Vinyl addition |
| C8 α-olefin | 1-octene | Vinyl addition |
| C15 α-olefin | 1-pentadecene | Vinyl addition |
| C5 α-olefin | 1-pentene | Vinyl addition |
| C14 α-olefin | 1-tetradecene | Vinyl addition |
| C13 α-olefin | 1-tridecene | Vinyl addition |
| C11 α-olefin | 1-undecene | Vinyl addition |
| 3,3DM1B | 3,3-Dimethyl-1-butene | Vinyl addition |
| 3M1B | 3-Methyl-1-butene | Vinyl addition |
| 4M1P | 4-Methyl-1-pentene | Vinyl addition |
| PE | Ethylene | Vinyl addition |
| PIB | Isobutylene | Vinyl addition |
| PP | Propylene | Vinyl addition |
| PTFE | Tetrafluoroethylene | Vinyl addition |
| VCH | Vinylcyclohexane | Vinyl addition |

## Siloxanes

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| PDPrS | Di-n-propylsiloxane | Si–O |
| PDES | Diethylsiloxane | Si–O |
| PDMS | Dimethylsiloxane | Si–O |
| PDPS | Diphenylsiloxane | Si–O |
| PMTFPS | Methyl(3,3,3-trifluoropropyl)siloxane | Si–O |
| PMAPS | Methyl(3-aminopropyl)siloxane | Si–O |
| PMES | Methylethylsiloxane | Si–O |
| PMHS | Methylhydrosiloxane | Si–O |
| PMPS | Methylphenylsiloxane | Si–O |
| PMVS | Methylvinylsiloxane | Si–O |

## Vinyls

| Code | Monomer or repeat unit | Connection |
| --- | --- | --- |
| m-DVB | 1,3-Divinylbenzene | Vinyl addition · 1 pendant C=C |
| p-DVB | 1,4-Divinylbenzene | Vinyl addition · 1 pendant C=C |
| ClEVE | 2-Chloroethyl vinyl ether | Vinyl addition |
| HEVE | 2-Hydroxyethyl vinyl ether | Vinyl addition |
| 2VP | 2-Vinylpyridine | Vinyl addition |
| 4BrS | 4-Bromostyrene | Vinyl addition |
| 4ClS | 4-Chlorostyrene | Vinyl addition |
| 4FS | 4-Fluorostyrene | Vinyl addition |
| 4HS | 4-Hydroxystyrene | Vinyl addition |
| 4MOS | 4-Methoxystyrene | Vinyl addition |
| 4MS | 4-Methylstyrene | Vinyl addition |
| 4tBS | 4-tert-Butylstyrene | Vinyl addition |
| VBC | 4-Vinylbenzyl chloride | Vinyl addition |
| 4VBP | 4-Vinylbiphenyl | Vinyl addition |
| 4VP | 4-Vinylpyridine | Vinyl addition |
| BzVE | Benzyl vinyl ether | Vinyl addition |
| EVE | Ethyl vinyl ether | Vinyl addition |
| iBVE | Isobutyl vinyl ether | Vinyl addition |
| iPeVE | Isopentyl vinyl ether | Vinyl addition |
| iPVE | Isopropyl vinyl ether | Vinyl addition |
| MVE | Methyl vinyl ether | Vinyl addition |
| nBVE | n-Butyl vinyl ether | Vinyl addition |
| nPeVE | n-Pentyl vinyl ether | Vinyl addition |
| nPVE | n-Propyl vinyl ether | Vinyl addition |
| NVP | N-Vinyl-2-pyrrolidone | Vinyl addition |
| NVA | N-Vinylacetamide | Vinyl addition |
| NVCL | N-Vinylcaprolactam | Vinyl addition |
| NVF | N-Vinylformamide | Vinyl addition |
| PhVE | Phenyl vinyl ether | Vinyl addition |
| sBVE | sec-Butyl vinyl ether | Vinyl addition |
| PS | Styrene | Vinyl addition |
| tBVE | tert-Butyl vinyl ether | Vinyl addition |
| VAc | Vinyl acetate | Vinyl addition |
| VBz | Vinyl benzoate | Vinyl addition |
| VBr | Vinyl bromide | Vinyl addition |
| VBu | Vinyl butyrate | Vinyl addition |
| PVC | Vinyl chloride | Vinyl addition |
| VF | Vinyl fluoride | Vinyl addition |
| VFm | Vinyl formate | Vinyl addition |
| VL | Vinyl laurate | Vinyl addition |
| VPiv | Vinyl pivalate | Vinyl addition |
| VPr | Vinyl propionate | Vinyl addition |
| VSt | Vinyl stearate | Vinyl addition |
| VDC | Vinylidene chloride | Vinyl addition |
| VDF | Vinylidene fluoride | Vinyl addition |
| VTES | Vinyltriethoxysilane | Vinyl addition |
| VTMS | Vinyltrimethoxysilane | Vinyl addition |
| αMS | α-Methylstyrene | Vinyl addition |

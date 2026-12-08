//go:build ignore

// Generates original NovaDrop extension icons (16, 32, 48, 128 px PNGs):
// a crisp steel-cobalt (#1D5FD6) rounded badge with a white downward arrow.
package main

import (
	"fmt"
	"image"
	"image/color"
	"image/png"
	"math"
	"os"
	"path/filepath"
)

func main() {
	outDir := filepath.Join("extension", "icons")
	if err := os.MkdirAll(outDir, 0o755); err != nil {
		fmt.Fprintf(os.Stderr, "mkdir %s: %v\n", outDir, err)
		os.Exit(1)
	}

	bg := color.NRGBA{R: 0x1D, G: 0x5F, B: 0xD6, A: 0xFF}
	fg := color.NRGBA{R: 0xFF, G: 0xFF, B: 0xFF, A: 0xFF}
	transparent := color.NRGBA{R: 0, G: 0, B: 0, A: 0}

	for _, size := range []int{16, 32, 48, 128} {
		img := image.NewNRGBA(image.Rect(0, 0, size, size))
		s := float64(size)
		radius := s * 0.22
		pad := s * 0.06

		for y := 0; y < size; y++ {
			for x := 0; x < size; x++ {
				fx := float64(x) + 0.5
				fy := float64(y) + 0.5

				if !inRoundedRect(fx, fy, pad, pad, s-pad, s-pad, radius) {
					img.SetNRGBA(x, y, transparent)
					continue
				}

				nx := fx / s
				ny := fy / s

				// Crisp downward arrow shaft + chevron + base tray bar.
				inShaft := nx >= 0.42 && nx <= 0.58 && ny >= 0.20 && ny <= 0.56
				inHead := ny >= 0.46 && ny <= 0.72 && math.Abs(nx-0.50) <= (0.72-ny)*0.95
				inBase := nx >= 0.25 && nx <= 0.75 && ny >= 0.76 && ny <= 0.84

				if inShaft || inHead || inBase {
					img.SetNRGBA(x, y, fg)
				} else {
					img.SetNRGBA(x, y, bg)
				}
			}
		}

		filePath := filepath.Join(outDir, fmt.Sprintf("icon%d.png", size))
		f, err := os.Create(filePath)
		if err != nil {
			fmt.Fprintf(os.Stderr, "create %s: %v\n", filePath, err)
			os.Exit(1)
		}
		if err := png.Encode(f, img); err != nil {
			_ = f.Close()
			fmt.Fprintf(os.Stderr, "encode %s: %v\n", filePath, err)
			os.Exit(1)
		}
		_ = f.Close()
		fmt.Printf("wrote %s\n", filePath)
	}
}

func inRoundedRect(x, y, x0, y0, x1, y1, r float64) bool {
	if x < x0 || x > x1 || y < y0 || y > y1 {
		return false
	}
	cx := math.Max(x0+r, math.Min(x, x1-r))
	cy := math.Max(y0+r, math.Min(y, y1-r))
	dx := x - cx
	dy := y - cy
	return dx*dx+dy*dy <= r*r
}

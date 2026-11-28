// Direct2D drawing of a snow::DrawList, onto a click-through overlay or an off-screen bitmap.
#pragma once
#include <windows.h>
#include <d2d1_3.h>
#include <d3d11.h>
#include <dcomp.h>
#include <dxgi1_3.h>
#include <wrl/client.h>
#include <array>
#include <vector>
#include "snow.hpp"

class Graphics {
public:
    /// `window` null: draw off screen (for the self test). Sizes are in pixels.
    bool create(HWND window, UINT width, UINT height, float dpi);
    /// False when the graphics device was lost and must be created again.
    bool draw(const snow::DrawList& list);
    bool clear() { snow::DrawList empty; return draw(empty); }
    /// Off screen only: the BGRA pixel of the last frame.
    bool pixel(UINT x, UINT y, std::array<BYTE, 4>& out);

private:
    template <class T> using Ptr = Microsoft::WRL::ComPtr<T>;
    Ptr<ID3D11Device> d3d;
    Ptr<ID2D1Factory1> factory;
    Ptr<ID2D1DeviceContext3> context;
    Ptr<IDXGISwapChain1> swapChain;
    Ptr<IDCompositionDevice> composition;
    Ptr<IDCompositionTarget> compositionTarget;
    Ptr<IDCompositionVisual> visual;
    Ptr<ID2D1Bitmap1> target, atlas;
    Ptr<ID2D1SpriteBatch> batch;
    Ptr<ID2D1SolidColorBrush> transparent;
    Ptr<ID2D1LinearGradientBrush> snowBrush;
    UINT width = 0, height = 0;
    float dpi = 96;
    std::vector<D2D1_RECT_F> destinations;
    std::vector<D2D1_RECT_U> sources;
    std::vector<D2D1_COLOR_F> colors;
    std::vector<D2D1_MATRIX_3X2_F> transforms;

    bool createAtlas();
    void add(const std::vector<snow::Sprite>& sprites);
};

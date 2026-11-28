#include "graphics.hpp"
#include <algorithm>
#include <cmath>

namespace {
constexpr UINT cell = 16, stride = cell + 2;   // atlas cells are padded so they never bleed together
}

bool Graphics::create(HWND window, UINT pixelWidth, UINT pixelHeight, float dotsPerInch) {
    width = pixelWidth; height = pixelHeight; dpi = dotsPerInch;
    const UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    HRESULT hr = E_FAIL;
    if (window)
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags, nullptr, 0, D3D11_SDK_VERSION, &d3d, nullptr, nullptr);
    if (FAILED(hr))   // no usable GPU: the software rasteriser still works
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, flags, nullptr, 0, D3D11_SDK_VERSION, &d3d, nullptr, nullptr);
    if (FAILED(hr)) return false;

    Ptr<IDXGIDevice> dxgi;
    Ptr<ID2D1Device> device;
    Ptr<ID2D1DeviceContext> base;
    if (FAILED(d3d.As(&dxgi))) return false;
    if (FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, factory.ReleaseAndGetAddressOf()))) return false;
    if (FAILED(factory->CreateDevice(dxgi.Get(), &device))) return false;
    if (FAILED(device->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &base))) return false;
    if (FAILED(base.As(&context))) return false;

    const auto format = D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED);
    if (window) {
        Ptr<IDXGIAdapter> adapter;
        Ptr<IDXGIFactory2> dxgiFactory;
        if (FAILED(dxgi->GetAdapter(&adapter)) || FAILED(adapter->GetParent(IID_PPV_ARGS(&dxgiFactory)))) return false;
        DXGI_SWAP_CHAIN_DESC1 desc = {};
        desc.Width = width; desc.Height = height;
        desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        desc.SampleDesc.Count = 1;
        desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
        desc.BufferCount = 2;
        desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
        desc.AlphaMode = DXGI_ALPHA_MODE_PREMULTIPLIED;
        if (FAILED(dxgiFactory->CreateSwapChainForComposition(d3d.Get(), &desc, nullptr, &swapChain))) return false;
        if (FAILED(DCompositionCreateDevice(dxgi.Get(), IID_PPV_ARGS(&composition)))) return false;
        if (FAILED(composition->CreateTargetForHwnd(window, TRUE, &compositionTarget))) return false;
        if (FAILED(composition->CreateVisual(&visual))) return false;
        visual->SetContent(swapChain.Get());
        compositionTarget->SetRoot(visual.Get());
        if (FAILED(composition->Commit())) return false;
        Ptr<IDXGISurface> surface;
        if (FAILED(swapChain->GetBuffer(0, IID_PPV_ARGS(&surface)))) return false;
        auto properties = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW, format, dpi, dpi);
        if (FAILED(context->CreateBitmapFromDxgiSurface(surface.Get(), &properties, &target))) return false;
    } else {
        auto properties = D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_TARGET, format, dpi, dpi);
        if (FAILED(context->CreateBitmap(D2D1::SizeU(width, height), nullptr, 0, &properties, &target))) return false;
    }
    context->SetTarget(target.Get());
    context->SetDpi(dpi, dpi);

    if (!createAtlas() || FAILED(context->CreateSpriteBatch(&batch))) return false;
    if (FAILED(context->CreateSolidColorBrush(D2D1::ColorF(0, 0, 0, 0), &transparent))) return false;
    // white at the crest, shading to #cfdcf0 where the snow meets the window
    D2D1_GRADIENT_STOP stops[2] = {{0, D2D1::ColorF(1, 1, 1, 1)}, {1, D2D1::ColorF(0xcfdcf0)}};
    Ptr<ID2D1GradientStopCollection> collection;
    if (FAILED(context->CreateGradientStopCollection(stops, 2, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, &collection))) return false;
    return SUCCEEDED(context->CreateLinearGradientBrush(
        D2D1::LinearGradientBrushProperties(D2D1::Point2F(0, 0), D2D1::Point2F(0, 1)), collection.Get(), &snowBrush));
}

// the four shapes, shrunk 4x so tiny flakes don't shimmer
bool Graphics::createAtlas() {
    std::vector<BYTE> pixels(stride * 4 * stride * 4, 0);
    const UINT rowBytes = stride * 4 * 4;
    for (UINT kind = 0; kind < 4; ++kind) {
        const std::vector<uint8_t> big = snow::sprite(static_cast<snow::Kind>(kind));
        const int factor = snow::spriteSize / cell;
        for (UINT y = 0; y < cell; ++y)
            for (UINT x = 0; x < cell; ++x) {
                int sum = 0;
                for (int j = 0; j < factor; ++j)
                    for (int i = 0; i < factor; ++i)
                        sum += big[((y * factor + j) * snow::spriteSize + x * factor + i) * 4 + 3];
                BYTE* out = &pixels[(y + 1) * rowBytes + (kind * stride + x + 1) * 4];
                std::fill_n(out, 4, static_cast<BYTE>(sum / (factor * factor)));
            }
    }
    auto properties = D2D1::BitmapProperties1(
        D2D1_BITMAP_OPTIONS_NONE, D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));
    return SUCCEEDED(context->CreateBitmap(D2D1::SizeU(stride * 4, stride), pixels.data(), rowBytes, &properties, &atlas));
}

void Graphics::add(const std::vector<snow::Sprite>& sprites) {
    for (const snow::Sprite& s : sprites) {
        const float half = s.size / 2;
        destinations.push_back(D2D1::RectF(s.x - half, s.y - half, s.x + half, s.y + half));
        const UINT left = s.kind * stride + 1;
        sources.push_back(D2D1::RectU(left, 1, left + cell, 1 + cell));
        colors.push_back(D2D1::ColorF(1, 1, 1, s.alpha));
        transforms.push_back(D2D1::Matrix3x2F::Rotation(s.angle * 57.29578f, D2D1::Point2F(s.x, s.y)));
    }
}

bool Graphics::draw(const snow::DrawList& list) {
    destinations.clear(); sources.clear(); colors.clear(); transforms.clear();
    add(list.behind);
    add(list.riders);
    batch->Clear();
    if (!destinations.empty() &&
        FAILED(batch->AddSprites(static_cast<UINT32>(destinations.size()), destinations.data(), sources.data(),
                                 colors.data(), transforms.data())))
        return false;
    auto sprites = [&](UINT32 start, UINT32 count) {
        if (count == 0) return;
        context->SetAntialiasMode(D2D1_ANTIALIAS_MODE_ALIASED);   // required by sprite batches
        context->DrawSpriteBatch(batch.Get(), start, count, atlas.Get(), D2D1_BITMAP_INTERPOLATION_MODE_LINEAR,
                                 D2D1_SPRITE_OPTIONS_NONE);
        context->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    };

    context->BeginDraw();
    context->Clear(D2D1::ColorF(0, 0, 0, 0));
    sprites(0, static_cast<UINT32>(list.behind.size()));
    // back to front: each window wipes what is behind it, then wears its own snow
    const float radius = 8;
    for (const snow::WindowDraw& window : list.windows) {
        const snow::Rect& f = window.frame;
        context->SetPrimitiveBlend(D2D1_PRIMITIVE_BLEND_COPY);
        context->FillRoundedRectangle(
            D2D1::RoundedRect(D2D1::RectF(f.x, f.y, f.x + f.w, f.y + f.h), radius, radius), transparent.Get());
        context->SetPrimitiveBlend(D2D1_PRIMITIVE_BLEND_SOURCE_OVER);
        if (window.outlineCount > 2) {
            Ptr<ID2D1PathGeometry> path;
            Ptr<ID2D1GeometrySink> sink;
            if (SUCCEEDED(factory->CreatePathGeometry(&path)) && SUCCEEDED(path->Open(&sink))) {
                const snow::Vec* points = &list.outline[window.outlineStart];
                sink->BeginFigure(D2D1::Point2F(points[0].x, points[0].y), D2D1_FIGURE_BEGIN_FILLED);
                for (UINT32 i = 1; i < window.outlineCount; ++i) sink->AddLine(D2D1::Point2F(points[i].x, points[i].y));
                sink->EndFigure(D2D1_FIGURE_END_CLOSED);
                if (SUCCEEDED(sink->Close())) {
                    snowBrush->SetStartPoint(D2D1::Point2F(0, window.crest));
                    snowBrush->SetEndPoint(D2D1::Point2F(0, f.y));
                    context->FillGeometry(path.Get(), snowBrush.Get());
                }
            }
        }
        sprites(static_cast<UINT32>(list.behind.size()) + window.riderStart, window.riderCount);
    }
    if (FAILED(context->EndDraw())) return false;
    if (swapChain) {
        const HRESULT hr = swapChain->Present(1, 0);
        if (hr == DXGI_ERROR_DEVICE_REMOVED || hr == DXGI_ERROR_DEVICE_RESET) return false;
    }
    return true;
}

bool Graphics::pixel(UINT x, UINT y, std::array<BYTE, 4>& out) {
    Ptr<ID2D1Bitmap1> staging;
    auto properties = D2D1::BitmapProperties1(
        D2D1_BITMAP_OPTIONS_CPU_READ | D2D1_BITMAP_OPTIONS_CANNOT_DRAW,
        D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED), dpi, dpi);
    if (FAILED(context->CreateBitmap(D2D1::SizeU(width, height), nullptr, 0, &properties, &staging))) return false;
    if (FAILED(staging->CopyFromBitmap(nullptr, target.Get(), nullptr))) return false;
    D2D1_MAPPED_RECT mapped;
    if (FAILED(staging->Map(D2D1_MAP_OPTIONS_READ, &mapped))) return false;
    const BYTE* p = mapped.bits + y * mapped.pitch + x * 4;
    std::copy(p, p + 4, out.begin());
    staging->Unmap();
    return true;
}

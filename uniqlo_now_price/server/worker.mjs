const productPaths = new Map([
  ['https://www.uniqlo.com', ['kr/api/commerce/v5/ko', 'jp/api/commerce/v5/ja']],
  ['https://www.gu-global.com', ['jp/api/commerce/v5/ja']],
]);

const listParameters = new Set([
  'flagCodes', 'limit', 'offset', 'productIds', 'q', 'path',
]);
const priceParameters = new Set([
  'withPrices', 'withStocks', 'includePreviousPrice', 'httpFailure',
]);

const jsonHeaders = {
  'Content-Type': 'application/json; charset=utf-8',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
};

function productUrl(value) {
  if (!value || value.length > 2048) return null;

  let url;
  try {
    url = new URL(value);
  } catch {
    return null;
  }
  if (url.username || url.password || url.hash) return null;

  for (const locale of productPaths.get(url.origin) ?? []) {
    const products = `/${locale}/products`;
    if (url.pathname === products) {
      const limit = url.searchParams.get('limit');
      if (/^[1-9]\d{0,2}$/.test(limit ?? '') && Number(limit) <= 100 &&
          [...url.searchParams.keys()].every((key) => listParameters.has(key))) {
        return url;
      }
    }
    if (url.pathname.startsWith(`${products}/`)) {
      const suffix = url.pathname.slice(products.length);
      if (/^\/[\w-]{1,24}\/price-groups\/[\w-]{1,12}\/l2s$/.test(suffix) &&
          [...url.searchParams].every(([key, value]) =>
            priceParameters.has(key) && (value === 'true' || value === 'false'))) {
        return url;
      }
    }
  }
  return null;
}

function errorResponse(status, error, extraHeaders = {}) {
  return Response.json({ error }, { status, headers: { ...jsonHeaders, ...extraHeaders } });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== '/api/uniqlo') return env.ASSETS.fetch(request);
    if (request.method !== 'GET') {
      return errorResponse(405, 'Method not allowed', { Allow: 'GET' });
    }

    const target = productUrl(url.searchParams.get('url'));
    if (!target) return errorResponse(400, 'Invalid product URL');

    try {
      const upstream = await fetch(target, {
        headers: { Accept: 'application/json', 'User-Agent': 'Mozilla/5.0' },
        // Do not follow redirects. Workers supports manual mode on our compatibility date.
        redirect: 'manual',
        cache: 'no-store',
        signal: AbortSignal.timeout(20000),
      });
      if (upstream.status >= 300 && upstream.status < 400) {
        await upstream.body?.cancel();
        return errorResponse(502, 'Product API redirected');
      }
      if (!upstream.ok) {
        await upstream.body?.cancel();
        return errorResponse(upstream.status, 'Product API returned an error');
      }
      const contentType = upstream.headers.get('Content-Type') ?? '';
      if (/^(?:text\/html|application\/xhtml\+xml)\b/i.test(contentType)) {
        await upstream.body?.cancel();
        return errorResponse(502, 'Product API returned a non-JSON response');
      }
      return new Response(upstream.body, { status: upstream.status, headers: jsonHeaders });
    } catch (error) {
      if (error?.name === 'TimeoutError' || error?.name === 'AbortError') {
        return errorResponse(504, 'Product API request timed out');
      }
      return errorResponse(502, 'Product API unavailable');
    }
  },
};

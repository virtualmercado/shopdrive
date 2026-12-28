import { Toaster } from "@/components/ui/toaster";
import AdminSubscriptionCheckout from "./pages/admin/AdminSubscriptionCheckout";
import { Toaster as Sonner } from "@/components/ui/sonner";
import { TooltipProvider } from "@/components/ui/tooltip";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { BrowserRouter, Routes, Route, Navigate, Outlet } from "react-router-dom";
import CookieConsentBanner from "@/components/CookieConsentBanner";
import Home from "./pages/Home";
import Login from "./pages/Login";
import Register from "./pages/Register";
import TemplateSignup from "./pages/TemplateSignup";
import TemplateUnavailable from "./pages/TemplateUnavailable";
import Dashboard from "./pages/dashboard/Dashboard";
import Products from "./pages/dashboard/Products";
import Orders from "./pages/dashboard/Orders";
import Customize from "./pages/dashboard/Customize";
import Settings from "./pages/dashboard/Settings";
import StorePreviewEnhanced from "./pages/dashboard/StorePreviewEnhanced";
import Messages from "./pages/dashboard/Messages";
import Financeiro from "./pages/dashboard/Financeiro";
import Support from "./pages/dashboard/Support";
import Marketing from "./pages/dashboard/Marketing";
import MarketingTutorial from "./pages/dashboard/MarketingTutorial";
import Reviews from "./pages/dashboard/Reviews";
import MinhaRede from "./pages/dashboard/MinhaRede";
import StoreOnboarding from "./pages/dashboard/StoreOnboarding";
import AdminStoreOnboarding from "./pages/admin/AdminStoreOnboarding";

import Shipping from "./pages/dashboard/Shipping";
import PaymentMethods from "./pages/dashboard/PaymentMethods";
import AsaasBaasActivation from "./pages/dashboard/AsaasBaasActivation";
import Receivables from "./pages/dashboard/Receivables";
import Customers from "./pages/dashboard/Customers";
import CustomerDetail from "./pages/dashboard/CustomerDetail";
import CatalogPDF from "./pages/dashboard/CatalogPDF";
import OnlineStore from "./pages/OnlineStore";
import StoreCategoryPage from "./pages/StoreCategoryPage";
import StorePromotionsPage from "./pages/StorePromotionsPage";
import StoreBrandPage from "./pages/StoreBrandPage";
import ReturnPolicyPage from "./pages/ReturnPolicyPage";
import AboutUsPage from "./pages/AboutUsPage";
import LandingAboutUs from "./pages/LandingAboutUs";
import EmailUnsubscribe from "./pages/EmailUnsubscribe";
import TermsOfUsePage from "./pages/TermsOfUsePage";
import PrivacyPolicyPage from "./pages/PrivacyPolicyPage";
import CookiePolicyPage from "./pages/CookiePolicyPage";
import HelpCenterPage from "./pages/HelpCenterPage";
import ContactPage from "./pages/ContactPage";
import ProductDetail from "./pages/ProductDetail";
import Checkout from "./pages/Checkout";
import OrderConfirmation from "./pages/OrderConfirmation";
import CustomerAuth from "./pages/CustomerAuth";
import CustomerAccount from "./pages/CustomerAccount";
import NotFound from "./pages/NotFound";
import PrintThermalOrder from "./pages/PrintThermalOrder";
import ComingSoon from "./pages/ComingSoon";
import StoreSearchResults from "./pages/StoreSearchResults";
import ResaleLanding from "./pages/ResaleLanding";
import PublicQuote from "./pages/PublicQuote";
import CatalogShareRedirect from "./pages/CatalogShareRedirect";
import ResetPassword from "./pages/ResetPassword";
import Onboarding from "./pages/Onboarding";
import { MerchantRoute } from "./components/MerchantRoute";
import { AdminRoute } from "./components/AdminRoute";
import { ProtectedRoute } from "./components/ProtectedRoute";
import { StoreSlugGuard, LegacyStoreRedirect } from "./components/StoreSlugGuard";
import { AuthProvider } from "./contexts/AuthContext";
import { TemplatePreviewProvider } from "./contexts/TemplatePreviewContext";
import { PublicStoreRuntime, usePublicStoreIdentity } from "@/contexts/PublicStoreRuntime";
import CustomDomainRoutes from "@/components/store/CustomDomainRoutes";

// Admin Panel Pages
import AdminLogin from "./pages/admin/AdminLogin";
import AdminDashboard from "./pages/admin/AdminDashboard";
import AdminCommandCenter from "./pages/admin/AdminCommandCenter";
import AdminAI from "./pages/admin/AdminAI";
import AdminSubscribers from "./pages/admin/AdminSubscribers";
import AdminInvoices from "./pages/admin/AdminInvoices";
import AdminAsaas from "./pages/admin/AdminAsaas";
import AdminAutomations from "./pages/admin/AdminAutomations";
import AdminIntegrations from "./pages/admin/AdminIntegrations";
import AdminReports from "./pages/admin/AdminReports";
import AdminSupport from "./pages/admin/AdminSupport";

import AdminCMS from "./pages/admin/AdminCMS";
import AdminMediaLibrary from "./pages/admin/AdminMediaLibrary";
import AdminLandingSupport from "./pages/admin/AdminLandingSupport";
import AdminCommunication from "./pages/admin/AdminCommunication";
import AdminBrandTemplates from "./pages/admin/AdminBrandTemplates";
import AdminBrandTemplateEdit from "./pages/admin/AdminBrandTemplateEdit";
import AdminBrandTemplateCatalog from "./pages/admin/AdminBrandTemplateCatalog";
import AdminBrandTemplatePreview from "./pages/admin/AdminBrandTemplatePreview";
import AdminPlatformSettings from "./pages/admin/AdminPlatformSettings";
import { MerchantStoreProvider } from "./contexts/MerchantStoreContext";

const authQueryClient = new QueryClient();
const publicQueryClient = new QueryClient();

const AuthRuntime = () => (
  <QueryClientProvider client={authQueryClient}>
    <AuthProvider>
      <Outlet />
    </AuthProvider>
  </QueryClientProvider>
);

const PublicRuntime = () => (
  <QueryClientProvider client={publicQueryClient}>
    <Outlet />
  </QueryClientProvider>
);

const HostRoutes = ({ children }: { children: React.ReactNode }) => {
  const { isCustomDomain } = usePublicStoreIdentity();
  if (isCustomDomain) return <QueryClientProvider client={publicQueryClient}><CustomDomainRoutes /></QueryClientProvider>;
  return <>{children}</>;
};

function App() {
  return (
    <TooltipProvider>
      <Toaster />
      <Sonner />
      <BrowserRouter>
        <TemplatePreviewProvider>
          <PublicStoreRuntime>
          <CookieConsentBanner />
          <HostRoutes>
          <Routes>
            <Route element={<AuthRuntime />}>
              <Route path="/login" element={<Login />} />
              <Route path="/reset-password" element={<ResetPassword />} />
              <Route path="/register" element={<Register />} />
              <Route path="/onboarding" element={<ProtectedRoute><Onboarding /></ProtectedRoute>} />

              {/* Admin Master Panel Routes */}
              <Route path="/gestor/login" element={<AdminLogin />} />
              <Route path="/gestor" element={<AdminRoute><AdminDashboard /></AdminRoute>} />
              <Route path="/gestor/comando-ia" element={<AdminRoute><AdminCommandCenter /></AdminRoute>} />
              <Route path="/gestor/inteligencia-artificial" element={<AdminRoute><AdminAI /></AdminRoute>} />
              <Route path="/gestor/assinantes" element={<AdminRoute><AdminSubscribers /></AdminRoute>} />
              <Route path="/gestor/configuracao-lojas" element={<AdminRoute><AdminStoreOnboarding /></AdminRoute>} />
              <Route path="/gestor/faturas" element={<AdminRoute><AdminInvoices /></AdminRoute>} />
              <Route path="/gestor/asaas" element={<AdminRoute><AdminAsaas /></AdminRoute>} />
              <Route path="/gestor/automacoes" element={<AdminRoute><AdminAutomations /></AdminRoute>} />
              <Route path="/gestor/comunicacao" element={<AdminRoute><AdminCommunication /></AdminRoute>} />
              <Route path="/gestor/templates-marca" element={<AdminRoute><AdminBrandTemplates /></AdminRoute>} />
              <Route path="/gestor/templates-marca/:templateId/editar" element={<AdminRoute><AdminBrandTemplateEdit /></AdminRoute>} />
              <Route path="/gestor/templates-marca/:templateId/catalogo" element={<AdminRoute><AdminBrandTemplateCatalog /></AdminRoute>} />
              <Route
                path="/gestor/templates-marca/:templateId/preview"
                element={
                  <AdminRoute>
                    <AdminBrandTemplatePreview />
                  </AdminRoute>
                }
              />
              <Route path="/gestor/integracoes" element={<AdminRoute><AdminIntegrations /></AdminRoute>} />
              <Route path="/gestor/cms" element={<AdminRoute><AdminCMS /></AdminRoute>} />
              <Route path="/gestor/biblioteca-midia" element={<AdminRoute><AdminMediaLibrary /></AdminRoute>} />
              <Route path="/gestor/relatorios" element={<AdminRoute><AdminReports /></AdminRoute>} />
              <Route path="/gestor/configuracoes" element={<AdminRoute><AdminPlatformSettings /></AdminRoute>} />
              <Route path="/gestor/suporte" element={<AdminRoute><AdminSupport /></AdminRoute>} />
              <Route path="/gestor/suporte-landing" element={<AdminRoute><AdminLandingSupport /></AdminRoute>} />
              <Route path="/gestor/seguranca" element={<Navigate to="/gestor/configuracoes?tab=logs-seguranca" replace />} />
              <Route path="/gestor/auditoria-imagens" element={<Navigate to="/gestor/configuracoes?tab=auditoria-imagens" replace />} />
              <Route path="/gestor/usuarios" element={<Navigate to="/gestor/configuracoes?tab=usuarios" replace />} />
              <Route path="/gestor/checkout-assinatura" element={<AdminSubscriptionCheckout />} />

              {/* Merchant Routes */}
              <Route element={<MerchantStoreProvider><Outlet /></MerchantStoreProvider>}>
              <Route path="/lojista" element={<MerchantRoute><Dashboard /></MerchantRoute>} />
              <Route path="/lojista/products" element={<MerchantRoute><Products /></MerchantRoute>} />

              <Route path="/lojista/orders" element={<MerchantRoute><Orders /></MerchantRoute>} />
              <Route path="/lojista/customers" element={<MerchantRoute><Customers /></MerchantRoute>} />
              <Route path="/lojista/customers/:customerId" element={<MerchantRoute><CustomerDetail /></MerchantRoute>} />
              <Route path="/lojista/shipping" element={<MerchantRoute><Shipping /></MerchantRoute>} />
              <Route path="/lojista/payment-methods" element={<MerchantRoute><PaymentMethods /></MerchantRoute>} />
              <Route path="/lojista/payment-methods/asaas" element={<MerchantRoute><AsaasBaasActivation /></MerchantRoute>} />
              <Route path="/lojista/contas-a-receber" element={<MerchantRoute><Receivables /></MerchantRoute>} />
              <Route path="/lojista/catalog-pdf" element={<MerchantRoute><CatalogPDF /></MerchantRoute>} />
              <Route path="/lojista/customize" element={<MerchantRoute><Customize /></MerchantRoute>} />
              <Route path="/lojista/settings" element={<MerchantRoute><Settings /></MerchantRoute>} />
              <Route path="/lojista/store" element={<MerchantRoute><StorePreviewEnhanced /></MerchantRoute>} />
              <Route path="/lojista/messages" element={<MerchantRoute><Messages /></MerchantRoute>} />
              <Route path="/lojista/financeiro" element={<MerchantRoute><Financeiro /></MerchantRoute>} />
              <Route path="/lojista/support" element={<MerchantRoute><Support /></MerchantRoute>} />
              <Route path="/lojista/marketing" element={<MerchantRoute><Marketing /></MerchantRoute>} />
              <Route path="/lojista/minha-rede" element={<MerchantRoute><MinhaRede /></MerchantRoute>} />
              <Route path="/lojista/reviews" element={<MerchantRoute><Reviews /></MerchantRoute>} />
              <Route path="/lojista/configuracao-loja" element={<MerchantRoute><StoreOnboarding /></MerchantRoute>} />
              <Route path="/lojista/marketing/tutorial/:tutorialId" element={<MerchantRoute><MarketingTutorial /></MerchantRoute>} />
              </Route>
            </Route>

            <Route element={<PublicRuntime />}>
              <Route path="/" element={<Home />} />
              <Route path="/criar-conta" element={<TemplateSignup />} />
              <Route path="/link-indisponivel" element={<TemplateUnavailable />} />

              {/* Public Store Routes */}
              <Route path="/buscar" element={<StoreSearchResults />} />

              {/* Legacy /loja/* URLs — permanent redirect to short URLs (preserves all shared links) */}
              <Route path="/loja/*" element={<LegacyStoreRedirect />} />

              {/* Landing Page Internal Routes (Coming Soon) */}
              <Route path="/sobre-nos" element={<LandingAboutUs />} />
              <Route path="/revenda/:slug" element={<ResaleLanding />} />
              <Route path="/blog" element={<ComingSoon />} />
              <Route path="/programa-de-afiliados" element={<ComingSoon />} />
              <Route path="/central-de-ajuda" element={<HelpCenterPage />} />
              <Route path="/fale-conosco" element={<ContactPage />} />
              <Route path="/termos-de-uso" element={<TermsOfUsePage />} />
              <Route path="/descadastro" element={<EmailUnsubscribe />} />
              <Route path="/politica-de-privacidade" element={<PrivacyPolicyPage />} />
              <Route path="/politica-de-cookies" element={<CookiePolicyPage />} />

              {/* Print Routes (no layout) */}
              <Route path="/print/thermal" element={<PrintThermalOrder />} />

              {/* Public Quote Route */}
              <Route path="/public/orcamento/:token" element={<PublicQuote />} />

              {/* Canonical short catalog link */}
              <Route path="/catalogo/:shareCode" element={<CatalogShareRedirect />} />

              {/* Short Store URLs — /:storeSlug/* (guarded against reserved slugs) */}
              <Route path="/:storeSlug" element={<StoreSlugGuard><OnlineStore /></StoreSlugGuard>} />
              <Route path="/:storeSlug/produtos" element={<StoreSlugGuard><StoreCategoryPage /></StoreSlugGuard>} />
              <Route path="/:storeSlug/categoria/:categoryId" element={<StoreSlugGuard><StoreCategoryPage /></StoreSlugGuard>} />
              <Route path="/:storeSlug/promocoes" element={<StoreSlugGuard><StorePromotionsPage /></StoreSlugGuard>} />
              <Route path="/:storeSlug/marca/:brandId" element={<StoreSlugGuard><StoreBrandPage /></StoreSlugGuard>} />
              <Route path="/:storeSlug/produto/:productId" element={<StoreSlugGuard><ProductDetail /></StoreSlugGuard>} />
              <Route path="/:storeSlug/checkout" element={<StoreSlugGuard><Checkout /></StoreSlugGuard>} />
              <Route path="/:storeSlug/pedido-confirmado/:orderId" element={<StoreSlugGuard><OrderConfirmation /></StoreSlugGuard>} />
              <Route path="/:storeSlug/trocas-e-devolucoes" element={<StoreSlugGuard><ReturnPolicyPage /></StoreSlugGuard>} />
              <Route path="/:storeSlug/sobre-nos" element={<StoreSlugGuard><AboutUsPage /></StoreSlugGuard>} />
              <Route path="/:storeSlug/auth" element={<StoreSlugGuard><CustomerAuth /></StoreSlugGuard>} />
              <Route path="/:storeSlug/conta" element={<StoreSlugGuard><CustomerAccount /></StoreSlugGuard>} />

              {/* ADD ALL CUSTOM ROUTES ABOVE THE CATCH-ALL "*" ROUTE */}
              <Route path="*" element={<NotFound />} />
            </Route>
          </Routes>
          </HostRoutes>
          </PublicStoreRuntime>
        </TemplatePreviewProvider>
      </BrowserRouter>
    </TooltipProvider>
  );
}

export default App;

import { ReactNode, useState, useEffect } from "react";
import { ScrollArea } from "@/components/ui/scroll-area";
import { 
  LayoutDashboard, 
  Package, 
  ShoppingCart, 
  Palette, 
  Settings, 
  Store,
  Menu,
  X,
  LogOut,
  Copy,
  Check,
  MessageCircle,
  Truck,
  Users,
  CreditCard,
  FileText,
  Wallet,
  HeadphonesIcon,
  Megaphone,
  Globe,
  Save,
  Loader2,
  AlertTriangle,
  Network,
  Receipt,
} from "lucide-react";
import { useMinhaRedeMenuVisible } from "@/hooks/useBrandNetwork";
import { Link, useLocation, useNavigate, useSearchParams } from "react-router-dom";
import { Button } from "@/components/ui/button";
import { cn } from "@/lib/utils";
import { useAsaasReceivablesAccess } from "@/hooks/useAsaasReceivablesAccess";
import { useAuth } from "@/hooks/useAuth";
import { supabase } from "@/integrations/supabase/client";
import { toast } from "sonner";
import { CustomDomainWizard } from "@/components/domain";
import { GlobalBillingAlert } from "@/components/billing/GlobalBillingAlert";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { clearTemplateEditorContext } from "@/hooks/useTemplateEditor";
import { syncTemplatePreviewState } from "@/lib/templatePreviewSync";
import { usePreferredStoreUrl } from "@/hooks/usePreferredStoreUrl";
import { useMerchantDomain } from "@/hooks/useMerchantDomain";
import { useMerchantStore } from "@/hooks/useMerchantStore";
import { delegatedMerchantRouteAllowed } from "@/lib/merchantStoreRules";
import { StoreSwitcher } from "@/components/network/ManagedStores";

// ShopDrive Official Logo for Dashboard
import sdLogo from "@/assets/logo-header-menu-sd.png";

// VM Official Colors - Fixed for the dashboard
const VM_PRIMARY_COLOR = '#6a1b9a';

interface DashboardLayoutProps {
  children: ReactNode;
  pageTitle?: string;
}

interface TemplateEditorContext {
  templateId: string;
  sourceProfileId: string;
  mode: string;
}

interface TemplateEditorCredentials {
  templateId: string;
  email: string;
  password: string;
}

const DashboardLayout = ({ children, pageTitle }: DashboardLayoutProps) => {
  const { storeId, client: merchantClient, delegated, stores } = useMerchantStore();
  const [sidebarOpen, setSidebarOpen] = useState(() => window.innerWidth >= 768);
  const [storeSlug, setStoreSlug] = useState<string>("");
  // Preferred public URL: active custom V2 domain when authorized, else the traditional ShopDrive URL.
  const { url: storeUrl, isCustomDomain: storeUrlIsCustomDomain } = usePreferredStoreUrl(storeSlug);
  const [copied, setCopied] = useState(false);
  const [domainWizardOpen, setDomainWizardOpen] = useState(false);
  const { presentation: domainPresentation, isLoading: domainLoading, loadError: domainLoadError } = useMerchantDomain();
  const [isSavingTemplate, setIsSavingTemplate] = useState(false);
  const [templateName, setTemplateName] = useState<string | null>(null);
  const [isTemplateEditorMode, setIsTemplateEditorMode] = useState(false);
  const [templateId, setTemplateId] = useState<string | null>(null);
  const [isLoggingIn, setIsLoggingIn] = useState(false);
  const [hasAttemptedLogin, setHasAttemptedLogin] = useState(false);
  const [mobileNavLocked, setMobileNavLocked] = useState(false);
  const location = useLocation();
  const navigate = useNavigate();
  const { signOut, user } = useAuth();
  const [searchParams] = useSearchParams();

  // Template editor mode detection from localStorage (persists across navigation)
  useEffect(() => {
    const checkTemplateEditorMode = async () => {
      // Check URL params first
      const urlTemplateId = searchParams.get('templateId');
      const urlMode = searchParams.get('mode');
      
      // Check localStorage for editor context
      let editorContext: TemplateEditorContext | null = null;
      try {
        const stored = localStorage.getItem('templateEditorContext');
        if (stored) {
          editorContext = JSON.parse(stored);
        }
      } catch {
        // Ignore parse errors
      }

      // Determine if we're in template editor mode
      const isFromUrl = urlMode === 'template-editor' && !!urlTemplateId;
      const isFromStorage = editorContext?.mode === 'template-editor' && !!editorContext?.templateId;
      
      if (isFromUrl || isFromStorage) {
        const tId = urlTemplateId || editorContext?.templateId || null;
        setIsTemplateEditorMode(true);
        setTemplateId(tId);

        // Read ephemeral credentials from sessionStorage (tab-scoped, not persisted)
        let pendingCredentials: TemplateEditorCredentials | null = null;
        try {
          const credRaw = sessionStorage.getItem('templateEditorCredentials');
          if (credRaw) {
            pendingCredentials = JSON.parse(credRaw);
          }
        } catch {
          // Ignore parse errors
        }

        // If we have credentials in sessionStorage and haven't attempted login yet
        // This switches the current session to the template profile
        if (pendingCredentials?.email && pendingCredentials?.password && !hasAttemptedLogin) {
          setHasAttemptedLogin(true);
          setIsLoggingIn(true);
          
          // Immediately remove credentials from sessionStorage — even if login
          // fails, we never want plaintext credentials lingering in storage.
          sessionStorage.removeItem('templateEditorCredentials');
          
          try {
            // Save full admin session before switching so we can restore without triggering SIGNED_OUT redirect
            const { data: currentSession } = await supabase.auth.getSession();
            if (currentSession?.session?.access_token && currentSession?.session?.refresh_token) {
              localStorage.setItem(
                'adminSessionToRestore',
                JSON.stringify({
                  access_token: currentSession.session.access_token,
                  refresh_token: currentSession.session.refresh_token,
                })
              );
            }
            localStorage.removeItem('adminSessionRefreshToken');
            
            // Do NOT call signOut() here — it revokes the admin session on the server,
            // making the saved refresh_token useless when we try to restore later.
            // signInWithPassword below will replace the local session without revoking the admin's server-side session.
            
            // Login as template profile
            const { error: loginError } = await supabase.auth.signInWithPassword({
              email: pendingCredentials.email,
              password: pendingCredentials.password,
            });

            if (loginError) {
              console.error('Error logging in as template profile:', loginError);
              toast.error('Erro ao acessar perfil do template. Verifique as credenciais.');
              clearTemplateEditorContext();
              navigate('/gestor/login');
              return;
            }
            
            toast.success('Conectado ao perfil do template!');
            
            // Force page reload to ensure all components fetch fresh data
            window.location.reload();
          } catch (error) {
            console.error('Error during session switch:', error);
            toast.error('Erro ao trocar sessão');
            clearTemplateEditorContext();
            navigate('/gestor/login');
          } finally {
            setIsLoggingIn(false);
          }
        }
      } else {
        setIsTemplateEditorMode(false);
        setTemplateId(null);
      }
    };

    checkTemplateEditorMode();
  }, [searchParams, navigate, hasAttemptedLogin]);

  useEffect(() => {
    const fetchStoreUrl = async () => {
      if (!storeId || isTemplateEditorMode) return;

      const { data: profile } = await merchantClient
        .from("profiles")
        .select("store_slug")
        .eq("id", storeId)
        .single();

      if (profile?.store_slug) {
        setStoreSlug(profile.store_slug);
      }
    };

    fetchStoreUrl();
  }, [storeId, merchantClient, isTemplateEditorMode]);

  // Fetch template name when in editor mode
  useEffect(() => {
    const fetchTemplateName = async () => {
      if (!templateId) return;

      const { data, error } = await supabase
        .from('brand_templates')
        .select('name')
        .eq('id', templateId)
        .maybeSingle();

      if (error) {
        console.warn('[TemplateEditor] não foi possível carregar nome do template', {
          template_id: templateId,
          error: error.message,
        });
        return;
      }

      if (data?.name) {
        setTemplateName(data.name);
      }
    };

    if (isTemplateEditorMode && templateId) {
      fetchTemplateName();
    }
  }, [templateId, isTemplateEditorMode]);

  const handleSaveTemplate = async () => {
    if (!templateId) return;

    setIsSavingTemplate(true);

    try {
      console.info('[TemplateSave] início', {
        template_id: templateId,
        started_at: new Date().toISOString(),
      });

      const syncResult = await syncTemplatePreviewState(templateId, {
        context: 'template-save',
        forceSync: true,
        enforceCompleteness: false,
      });

      console.info('[TemplateSave] sincronização executada', syncResult);

      if (syncResult.missingBlocks.length > 0) {
        toast.warning(`Template salvo com sincronização parcial: ${syncResult.missingBlocks.join(', ')}.`);
      } else {
        toast.success('Template salvo com sincronização completa para preview.');
      }
    } catch (error: any) {
      const message = error instanceof Error ? error.message : 'Falha desconhecida na sincronização';
      console.error('[TemplateSave] falha na sincronização pós-salvamento', {
        template_id: templateId,
        error: message,
      });
      toast.error(`Falha na sincronização do preview: ${message}`);
    } finally {
      setIsSavingTemplate(false);
    }
  };

  const handleExitTemplateMode = async () => {
    // Clear template editor context first
    clearTemplateEditorContext();

    // Load saved admin session (new + legacy key)
    const savedAdminSessionRaw = localStorage.getItem('adminSessionToRestore');
    const legacyRefreshToken = localStorage.getItem('adminSessionRefreshToken');
    localStorage.removeItem('adminSessionToRestore');
    localStorage.removeItem('adminSessionRefreshToken');

    // 1) Preferred path: use refreshSession with the saved refresh_token.
    // We avoid setSession because the access_token may be expired; refreshSession
    // uses only the refresh_token (which is still valid because we no longer call
    // signOut when entering template mode).
    let refreshToken: string | null = null;

    if (savedAdminSessionRaw) {
      try {
        const parsed = JSON.parse(savedAdminSessionRaw) as { access_token?: string; refresh_token?: string };
        refreshToken = parsed?.refresh_token || null;
      } catch (err) {
        console.error('Error parsing saved admin session:', err);
      }
    }

    // Use legacy key as fallback
    if (!refreshToken && legacyRefreshToken) {
      refreshToken = legacyRefreshToken;
    }

    if (refreshToken) {
      try {
        const { error } = await supabase.auth.refreshSession({ refresh_token: refreshToken });
        if (!error) {
          console.info('[TemplateExit] Admin session restored via refreshSession');
          window.location.href = '/gestor/templates-marca';
          return;
        }
        console.error('[TemplateExit] Failed to restore admin session:', error);
      } catch (err) {
        console.error('[TemplateExit] Error restoring admin session:', err);
      }
    }

    // 2) Final fallback — redirect to admin login
    console.warn('[TemplateExit] Could not restore admin session, redirecting to login');
    window.location.href = '/gestor/login';
  };

  const handleCopyLink = async () => {
    if (!storeUrl) return;
    
    try {
      await navigator.clipboard.writeText(storeUrl);
      setCopied(true);
      toast.success("Link copiado!");
      setTimeout(() => setCopied(false), 2000);
    } catch (error) {
      toast.error("Erro ao copiar link");
    }
  };

  const showMinhaRede = useMinhaRedeMenuVisible();
  const showReceivables = useAsaasReceivablesAccess();
  const menuItems = [
    { icon: LayoutDashboard, label: "Dashboard", path: "/lojista" },
    { icon: Package, label: "Produtos", path: "/lojista/products" },
    { icon: ShoppingCart, label: "Pedidos", path: "/lojista/orders" },
    { icon: Users, label: "Clientes", path: "/lojista/customers" },
    { icon: Truck, label: "Editar Frete", path: "/lojista/shipping" },
    { icon: CreditCard, label: "Gateway de Pagamento", path: "/lojista/payment-methods" },
    ...(showReceivables ? [{ icon: Receipt, label: "Contas a Receber", path: "/lojista/contas-a-receber" }] : []),
    { icon: FileText, label: "Catálogo PDF", path: "/lojista/catalog-pdf" },
    { icon: Store, label: "Minha Loja", path: "/lojista/store" },
    { icon: Palette, label: "Personalizar", path: "/lojista/customize" },
    { icon: Megaphone, label: "Marketing", path: "/lojista/marketing" },
    ...(showMinhaRede || stores.length > 0 ? [{ icon: Network, label: "Minha Rede", path: "/lojista/minha-rede" }] : []),
    { icon: MessageCircle, label: "Mensagens", path: "/lojista/messages" },
    { icon: Wallet, label: "Financeiro", path: "/lojista/financeiro" },
    { icon: HeadphonesIcon, label: "Suporte / Tickets", path: "/lojista/support" },
    { icon: Settings, label: "Configurações", path: "/lojista/settings" },
  ].filter((item) => !delegated || delegatedMerchantRouteAllowed(item.path));

  // Helper to generate nav link with template params preserved
  const getNavPath = (basePath: string) => {
    if (isTemplateEditorMode && templateId) {
      return `${basePath}?templateId=${templateId}&mode=template-editor`;
    }
    return basePath;
  };

  const handleLogout = async () => {
    const { flushCatalogBeforeLeave } = await import("@/lib/catalog-v2/editorial/navigationSave");
    if (!await flushCatalogBeforeLeave()) return;
    if (isTemplateEditorMode) {
      await handleExitTemplateMode();
    } else {
      await signOut();
      navigate("/", { replace: true });
    }
  };

  // Show loading when logging in to template profile
  if (isLoggingIn) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-muted/30">
        <div className="text-center space-y-4">
          <Loader2 className="h-8 w-8 animate-spin mx-auto text-primary" />
          <p className="text-muted-foreground">Acessando perfil do template...</p>
        </div>
      </div>
    );
  }

  return (
    <div className="min-h-screen bg-muted/30">
      {/* Sidebar - Always uses VM official purple color */}
      {/* Mobile: off-canvas overlay */}
      <aside 
        className={cn(
          "fixed left-0 top-0 h-full text-white z-50 transition-all duration-300 flex flex-col",
          // Mobile: full width when open, hidden when closed
          "w-64 md:w-64",
          sidebarOpen ? "translate-x-0" : "-translate-x-full md:translate-x-0 md:w-20"
        )}
        style={{ backgroundColor: VM_PRIMARY_COLOR }}
      >
        <div className="p-4 border-b border-white/10">
          <div className="flex items-center justify-between">
            {(sidebarOpen || window.innerWidth < 768) && (
              <Link to="/" className="flex items-center">
                <img 
                  src={sdLogo} 
                  alt="ShopDrive" 
                  className="h-5 md:h-6"
                />
              </Link>
            )}
            <Button
              variant="ghost"
              size="icon"
              onClick={() => setSidebarOpen(!sidebarOpen)}
              className="text-white hover:bg-white/10"
            >
              {sidebarOpen ? <X className="h-5 w-5" /> : <Menu className="h-5 w-5" />}
            </Button>
          </div>
        </div>

        <ScrollArea className="flex-1 h-[calc(100vh-140px)]">
          <nav className="p-4 space-y-2">
            {menuItems.map((item) => {
              const isActive = location.pathname === item.path;
              
              return (
                <Link
                  key={item.path}
                  data-catalog-save-handled="true"
                  to={getNavPath(item.path)}
                  onClick={async (e) => {
                    if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0) return;
                    if (mobileNavLocked) {
                      e.preventDefault();
                      return;
                    }
                    e.preventDefault();
                    const { flushCatalogBeforeLeave } = await import("@/lib/catalog-v2/editorial/navigationSave");
                    if (!await flushCatalogBeforeLeave()) return;
                    setMobileNavLocked(true);

                    if (window.innerWidth < 768) {
                      // Mobile: highlight → close sidebar → navigate after transition
                      setTimeout(() => {
                        setSidebarOpen(false);
                        setTimeout(() => {
                          setMobileNavLocked(false);
                          navigate(getNavPath(item.path));
                        }, 300);
                      }, 100);
                    } else {
                      // Desktop/Tablet: highlight → micro-delay → navigate, menu stays open
                      setTimeout(() => {
                        setMobileNavLocked(false);
                        navigate(getNavPath(item.path));
                      }, 100);
                    }
                  }}
                  className={cn(
                    "flex items-center gap-3 px-3 py-2 rounded-lg transition-colors text-white",
                    isActive 
                      ? "bg-white/20 font-medium" 
                      : "hover:bg-white/10 active:bg-white/25"
                  )}
                >
                  <item.icon className="h-5 w-5 flex-shrink-0" />
                  {(sidebarOpen || window.innerWidth < 768) && <span className="text-sm">{item.label}</span>}
                </Link>
              );
            })}
          </nav>
        </ScrollArea>

        <div className="p-4 border-t border-white/10">
          <Button
            variant="ghost"
            onClick={handleLogout}
            className={cn(
              "w-full justify-start gap-3 text-white hover:bg-white/10",
              !sidebarOpen && "md:justify-center"
            )}
          >
            <LogOut className="h-5 w-5" />
            {(sidebarOpen || window.innerWidth < 768) && <span>Sair</span>}
          </Button>
        </div>
      </aside>
      
      {/* Mobile overlay backdrop with fade transition */}
      <div 
        className={cn(
          "fixed inset-0 bg-black/50 z-40 md:hidden transition-opacity duration-300",
          sidebarOpen ? "opacity-100 pointer-events-auto" : "opacity-0 pointer-events-none"
        )}
        onClick={() => setSidebarOpen(false)}
      />

      {/* Main Content */}
      <div 
        className={cn(
          "transition-all duration-300",
          // Mobile: no margin (sidebar is overlay)
          // Desktop: margin based on sidebar state
          "ml-0 md:ml-20",
          sidebarOpen && "md:ml-64"
        )}
      >
        {/* Mobile hamburger button when sidebar closed */}
        <button
          onClick={() => setSidebarOpen(true)}
          className="fixed top-4 left-4 z-40 md:hidden p-2 rounded-lg bg-white shadow-md border"
          style={{ display: sidebarOpen ? 'none' : 'block' }}
        >
          <Menu className="h-5 w-5" style={{ color: VM_PRIMARY_COLOR }} />
        </button>
        
        {/* Template Editor Mode Banner */}
        {isTemplateEditorMode && (
          <div className="bg-amber-500 text-white px-6 py-3 flex items-center justify-between">
            <div className="flex items-center gap-3">
              <AlertTriangle className="h-5 w-5" />
              <div>
                <span className="font-medium">Modo Edição de Template:</span>
                <span className="ml-2">{templateName || 'Carregando...'}</span>
              </div>
            </div>
            <div className="flex items-center gap-3">
              <Button
                variant="secondary"
                size="sm"
                onClick={handleSaveTemplate}
                disabled={isSavingTemplate}
                className="bg-white text-amber-600 hover:bg-amber-50"
              >
                {isSavingTemplate ? (
                  <>
                    <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                    Salvando...
                  </>
                ) : (
                  <>
                    <Save className="h-4 w-4 mr-2" />
                    Salvar Template
                  </>
                )}
              </Button>
              <Button
                variant="ghost"
                size="sm"
                onClick={handleExitTemplateMode}
                className="text-white hover:bg-amber-600"
              >
                <X className="h-4 w-4 mr-2" />
                Fechar Editor
              </Button>
            </div>
          </div>
        )}

        {/* Header */}
        <header className="bg-white border-b sticky top-0 z-30">
          <div className="px-4 md:px-6 py-3 md:py-4">
            <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-3 sm:gap-4">
              {/* Title with left padding on mobile for hamburger menu */}
              <h1 className="text-lg md:text-2xl font-bold text-foreground pl-10 md:pl-0 truncate max-w-full">
                {isTemplateEditorMode 
                  ? `Editando Template: ${templateName || '...'}` 
                  : pageTitle || menuItems.find(item => item.path === location.pathname)?.label || "Dashboard"
                }
              </h1>
              {!isTemplateEditorMode && <StoreSwitcher />}
              
              {/* Store Link Badge - Uses VM official colors (hide in template mode) */}
              {storeUrl && !isTemplateEditorMode && (
                <div className="flex flex-col sm:flex-row items-start sm:items-center gap-2 sm:gap-3 w-full sm:w-auto px-3 sm:px-4 py-2 bg-white border border-gray-200 rounded-lg shadow-sm overflow-hidden">
                  <span className="text-sm font-medium text-black flex-shrink-0">Seu Link:</span>
                  <a 
                    href={storeUrl} 
                    target="_blank" 
                    rel="noopener noreferrer"
                    className="text-xs sm:text-sm hover:opacity-70 font-medium transition-opacity text-primary truncate max-w-[200px] sm:max-w-none"
                  >
                    {storeUrl}
                  </a>
                  <div className="flex items-center gap-2 flex-shrink-0">
                    <Button
                      variant="ghost"
                      size="icon"
                      onClick={handleCopyLink}
                      className="h-8 w-8 hover:bg-gray-100 transition-colors flex-shrink-0"
                    >
                      {copied ? (
                        <Check className="h-4 w-4 text-green-600" />
                      ) : (
                        <Copy className="h-4 w-4 text-gray-600" />
                      )}
                    </Button>
                    <Button
                      variant="link"
                      onClick={() => setDomainWizardOpen(true)}
                      disabled={delegated || domainLoading || !!domainLoadError}
                      aria-label={domainLoading ? "Carregando domínio" : domainPresentation.ctaLabel}
                      title={domainLoading ? "Carregando domínio" : domainPresentation.ctaLabel}
                      className="h-auto p-0 text-xs gap-1"
                    >
                      <Globe className="h-3 w-3" />
                      <span className="hidden sm:inline">{domainLoading ? "Carregando domínio…" : domainPresentation.ctaLabel}</span>
                      <span className="sm:hidden">Domínio</span>
                    </Button>
                  </div>
                </div>
              )}

              {storeUrl && !isTemplateEditorMode && (
                <div className="flex items-center gap-4 flex-shrink-0">
                  {storeUrlIsCustomDomain ? (
                    <a href={storeUrl} target="_blank" rel="noopener noreferrer">
                      <Button
                        className="gap-2 transition-all hover:opacity-90 bg-primary text-primary-foreground hover:bg-primary/90 text-sm"
                      >
                        <Store className="h-4 w-4" />
                        <span className="hidden sm:inline">Ver Loja</span>
                        <span className="sm:hidden">Loja</span>
                      </Button>
                    </a>
                  ) : (
                    <Link to={`/${storeUrl.split('/').pop()}`}>
                      <Button
                        className="gap-2 transition-all hover:opacity-90 bg-primary text-primary-foreground hover:bg-primary/90 text-sm"
                      >
                        <Store className="h-4 w-4" />
                        <span className="hidden sm:inline">Ver Loja</span>
                        <span className="sm:hidden">Loja</span>
                      </Button>
                    </Link>
                  )}
                </div>
              )}
            </div>
          </div>
        </header>

        {/* Global Billing Alert - Appears below header (hide in template mode) */}
        {!isTemplateEditorMode && !delegated && <GlobalBillingAlert />}

        {/* Page Content */}
        <main className="p-6 page-enter" data-page-content style={{ paddingBottom: "calc(1.5rem + var(--cookie-banner-height, 0px) + env(safe-area-inset-bottom, 0px))" }}>
          {children}
        </main>
      </div>

      <CustomDomainWizard open={domainWizardOpen} onOpenChange={setDomainWizardOpen} />
    </div>
  );
};

export default DashboardLayout;

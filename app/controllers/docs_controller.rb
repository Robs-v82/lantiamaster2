class DocsController < ApplicationController

	def compliance
		respond_to do |format|
			format.html
			format.pdf do
				render pdf: "Lantia_Compliance_Documentacion",
				       template: "docs/compliance",
				       formats: [:html],
				       layout: "compliance_pdf",
				       page_size: "A4",
				       margin: { top: 15, bottom: 18, left: 12, right: 12 },
				       disposition: "attachment",
				       footer: { center: "Lantia Compliance · Documentación · Página [page] de [topage]", font_size: 8 }
			end
		end
	end
	
end
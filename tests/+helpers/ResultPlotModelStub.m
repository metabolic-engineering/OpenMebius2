classdef ResultPlotModelStub < handle

    properties
        ModelTable table = table()
        MetaboliteTable table = table()
        BiomassTable table = table()
        PathwayData openmebius.application.model.ModelPathwayData = ...
            openmebius.application.model.ModelPathwayData()
    end

    methods

        function value = getModelTable(obj)
            value = obj.ModelTable;
        end
        function value = getMetaboliteTable(obj)
            value = obj.MetaboliteTable;
        end
        function value = getBiomassTable(obj)
            value = obj.BiomassTable;
        end

        function value = getPathwayData(obj)

            value = obj.PathwayData;

        end

    end

end
